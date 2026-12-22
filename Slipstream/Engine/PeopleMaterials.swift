import Foundation
import Compression
import Metal

/// What a surface that belongs to a person is made of, for `Shaders/Gfx/People.msl` (`DrawUniforms.cloak.z`, which only
/// the cloak pass uses otherwise, and never for these). 0 is everything else in the world.
enum PeopleMaterial {
    static let skin: Float = 1, eyes: Float = 2, hair: Float = 3, cloth: Float = 4, nylon: Float = 5, hard: Float = 6
    static let leather: Float = 7, gun: Float = 8, glove: Float = 9, sleeve: Float = 10

    /// `--plain-people`, for pictures and timings only: everybody shaded as the rest of the world is.
    static let off = CommandLine.arguments.contains("--plain-people")

    /// By the piece's name in soldier.json, fp_arms.json or custom.json: what it is made of. `arms` for the first-person
    /// ones, whose parts are named by what they are of the arm.
    static func of(_ piece: String) -> Float {
        if off { return 0 }
        let name = piece.hasPrefix("Soldier.") || piece.hasPrefix("FP.") ? String(piece.split(separator: ".").last ?? "") : piece
        let lower = name.lowercased()
        if lower.hasPrefix("hair") || lower.hasPrefix("afro") || lower.hasPrefix("ponytail") || lower.hasPrefix("eyelash") || lower.hasPrefix("eyebrow") { return hair }
        if lower.contains("glove") { return glove }
        if lower.contains("strap") { return nylon }
        if lower.contains("sleeve") || lower.contains("roll") || lower.contains("hem") || lower.contains("tab") { return sleeve }
        switch lower {
        case "skin", "head", "arms", "hands", "body": return skin
        case "eyes": return eyes
        case "uniform", "shirt", "trousers", "wrap", "brim": return cloth
        case "soft", "pack", "strap": return nylon
        case "hard", "packhard": return hard
        case "boots", "shoes": return leather
        default: return 0
        }
    }

    /// The models that are held in the hands, or fixed to what is.
    static let held: Set<String> = [
        "ak_rifle", "m4_carbine", "mp5_smg", "bolt_action_rifle_7_62", "fal_rifle", "pump_shotgun", "auto_shotgun", "m249_lmg", "desert_eagle",
        "service_pistol", "pistol_shotgun", "rocket_launcher", "fifty_cal", "uzi", "rocket_pistol", "rocket_pistol_drum", "ugl_launcher",
        "combat_knife", "weapon_light", "weapon_light_pistol", "laser_module", "optic_digital", "optic_digital_mini", "optic_holo",
        "optic_marksman_digital", "optic_mini", "optic_reddot", "optic_sniper", "optic_sniper_digital", "launcher_grenade", "frag_grenade",
    ]
    static func model(_ name: String) -> Float { off ? 0 : held.contains(name) ? gun : name.hasPrefix("bandana_") ? cloth : 0 }
}

/// A character's mesh as it is kept in `Assets/human/<id>.bin`: the game's own structs one after another, or packed
/// small (it starts "PEO1"; `Tools/human_bin.py` writes it and says how). Either way, what comes out is the plain form.
enum PackedMesh {
    static func plain(_ data: Data, vertices n: Int, indices m: Int) -> Data? {
        let plainSize = n * (MemoryLayout<Vertex>.stride + MemoryLayout<SkinVertex>.stride) + m * 4
        guard data.count > 28, data.prefix(4) == Data("PEO1".utf8) else { return data.count == plainSize ? data : nil }
        let head = data.withUnsafeBytes { raw in
            (raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self), raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self),
             (0..<4).map { raw.loadUnaligned(fromByteOffset: 12 + $0 * 4, as: Float.self) })
        }
        guard Int(head.0) == n, Int(head.1) == m else { return nil }
        // Eight columns of two bytes, three of one, eight more of one; then the indices, of four.
        let rawSize = n * (8 * 2 + 3 + 8) + m * 4
        var raw = [UInt8](repeating: 0, count: rawSize)
        let got = data.withUnsafeBytes { src in
            compression_decode_buffer(&raw, rawSize, src.bindMemory(to: UInt8.self).baseAddress! + 28, data.count - 28, nil, COMPRESSION_ZLIB)
        }
        guard got == rawSize else { return nil }

        var out = Data(count: plainSize)
        out.withUnsafeMutableBytes { dst in
            let v = dst.baseAddress!.assumingMemoryBound(to: Float.self)
            let s = (dst.baseAddress! + n * 48).assumingMemoryBound(to: Float.self)
            let tri = (dst.baseAddress! + n * 80).assumingMemoryBound(to: UInt32.self)
            raw.withUnsafeBufferPointer { b in
                var at = 0
                func words(_ body: (Int, UInt16) -> Void) {
                    var sum: UInt16 = 0
                    for i in 0..<n {
                        sum &+= UInt16(b[at + i]) | UInt16(b[at + n + i]) << 8
                        body(i, sum)
                    }
                    at += n * 2
                }
                func bytes(_ body: (Int, UInt8) -> Void) {
                    var sum: UInt8 = 0
                    for i in 0..<n { sum &+= b[at + i]; body(i, sum) }
                    at += n
                }
                for k in 0..<3 { words { v[$0 * 12 + k] = Float(Int16(bitPattern: $1)) * (3.0 / 32767) } }
                for k in 3..<6 { words { v[$0 * 12 + k] = Float(Int16(bitPattern: $1)) / 1023 } }
                for k in 6..<8 { words { v[$0 * 12 + k] = head.2[k - 6] + Float($1) / 65535 * head.2[k - 4] } }
                for k in [8, 9, 11] { bytes { v[$0 * 12 + k] = Float($1) / 255 } }
                for k in 0..<4 { bytes { s[$0 * 8 + k] = Float($1) } }
                for k in 4..<8 { bytes { s[$0 * 8 + k] = Float($1) / 255 } }
                for i in 0..<n {
                    let w = s + i * 8 + 4
                    let sum = max(w[0] + w[1] + w[2] + w[3], 1e-6)
                    for k in 0..<4 { w[k] /= sum }
                }
                var sum: UInt32 = 0
                for i in 0..<m {
                    let low = UInt32(b[at + i]) | UInt32(b[at + m + i]) << 8
                    sum &+= low | UInt32(b[at + 2 * m + i]) << 16 | UInt32(b[at + 3 * m + i]) << 24
                    tri[i] = sum
                }
            }
        }
        return out
    }
}
