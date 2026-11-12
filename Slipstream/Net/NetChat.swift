import Foundation

/// A message on its way to everyone.
struct ChatMessage: Equatable {
    var name: String
    var team: UInt8
    var text: String
}

/// Client to host: one thing they said, sent again until the host confirms it, and how much of the chat they've heard.
/// With `seq` 0 it says nothing and only confirms.
struct ChatSayPacket: Equatable {
    var seq: UInt32 = 0
    var heard: UInt32 = 0
    var text = ""

    func encode() -> Data {
        var w = ByteWriter(kind: .chatSay)
        w.u32(seq)
        w.u32(heard)
        w.string(text)
        return w.data
    }

    init(seq: UInt32 = 0, heard: UInt32 = 0, text: String = "") {
        self.seq = seq
        self.heard = heard
        self.text = text
    }

    init?(_ r: inout ByteReader) {
        seq = r.u32()
        heard = r.u32()
        text = r.string()
        if !r.ok { return nil }
    }
}

/// Host to client: the messages they haven't confirmed. This has its own packets, not the match's events, because
/// the lobby has to carry it too.
struct ChatLogPacket: Equatable {
    /// The newest of this client's own messages the host has taken.
    var said: UInt32 = 0
    /// The number of messages[0]; later ones follow in order.
    var firstSeq: UInt32 = 0
    var messages: [ChatMessage] = []

    func encode() -> Data {
        var w = ByteWriter(kind: .chatLog)
        w.u32(said)
        w.u32(firstSeq)
        w.u8(UInt8(clamping: messages.count))
        for m in messages {
            w.string(m.name)
            w.u8(m.team)
            w.string(m.text)
        }
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader) {
        said = r.u32()
        firstSeq = r.u32()
        for _ in 0..<Int(r.u8()) {
            let name = r.string(), team = r.u8(), text = r.string()
            messages.append(ChatMessage(name: name, team: team, text: text))
        }
        if !r.ok { return nil }
    }
}

/// Everything said lately, numbered from 1, kept for anyone who hasn't confirmed it yet.
struct ChatLog {
    private var messages: [ChatMessage] = []
    private(set) var latest: UInt32 = 0

    private static let keep = 256

    mutating func append(_ m: ChatMessage) {
        messages.append(m)
        latest += 1
        if messages.count > ChatLog.keep { messages.removeFirst() }
    }

    /// What comes after `seq`, as much as fits one packet. Anything too old to still be here is skipped.
    func unheard(after seq: UInt32, budget: Int = 1100) -> (first: UInt32, messages: [ChatMessage]) {
        let oldest = latest - UInt32(messages.count) + 1
        let first = Swift.max(seq + 1, oldest)
        guard first <= latest else { return (latest + 1, []) }
        var out: [ChatMessage] = []
        var size = 0
        for m in messages[Int(first - oldest)...] {
            size += m.name.utf8.count + m.text.utf8.count + 3
            if size > budget && !out.isEmpty { break }
            out.append(m)
            if out.count == 255 { break }
        }
        return (first, out)
    }
}
