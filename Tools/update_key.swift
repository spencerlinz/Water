// Makes the key this Mac signs builds with, once, and writes its public half into the game's source.
//
//   swift Tools/update_key.swift <private key file> <Swift file for the public key>
//
// The private key is 32 random bytes kept outside the project, readable only by you. Anyone who has it can make
// updates your friends' games will accept, so it is never printed, never copied into the app and never sent anywhere.
// If the file is there already it is used as it is: this never replaces a key. Losing it means friends must install
// by hand once more, because their games trust only the old one.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: swift Tools/update_key.swift <private key file> <Swift file for the public key>\n".utf8))
    exit(2)
}
let keyFile = URL(fileURLWithPath: arguments[1]), sourceFile = URL(fileURLWithPath: arguments[2])
let fm = FileManager.default
let key: Curve25519.Signing.PrivateKey
if fm.fileExists(atPath: keyFile.path) {
    guard let text = try? String(contentsOf: keyFile, encoding: .utf8),
          let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let found = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        FileHandle.standardError.write(Data("\(keyFile.path) is there but is not a key. Nothing was changed.\n".utf8))
        exit(1)
    }
    key = found
} else {
    key = Curve25519.Signing.PrivateKey()
    try fm.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    let written = fm.createFile(atPath: keyFile.path, contents: Data((key.rawRepresentation.base64EncodedString() + "\n").utf8), attributes: [.posixPermissions: 0o600])
    guard written else {
        FileHandle.standardError.write(Data("Couldn't write \(keyFile.path).\n".utf8))
        exit(1)
    }
    print("Made a new signing key at \(keyFile.path). Keep a copy somewhere safe.")
}
let source = """
/// Written by Tools/update_key.swift: the public half of the key this project's builds are signed with. A game
/// takes an update only if it adds up to a listing signed by the private half, which stays on the Mac that makes
/// the builds. This half is no secret.
enum UpdateKey {
    static let publicKey = "\(key.publicKey.rawRepresentation.base64EncodedString())"
}

"""
if (try? String(contentsOf: sourceFile, encoding: .utf8)) != source {
    try source.write(to: sourceFile, atomically: true, encoding: .utf8)
    print("Wrote the public key to \(sourceFile.path).")
}
