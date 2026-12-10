import Foundation
import CryptoKit
import Security

/// Updating a friend's game from the host's.
///
/// Someone who joins with an older build is told so, and can take the host's: their game fetches only the files that
/// differ, over the connection it already has, puts the new app together beside the old one, checks it, swaps the
/// two and starts again. Nothing is taken on trust from the host. Every build made on the Mac that holds the signing
/// key is signed with it, and a game accepts only an app whose every file adds up to a signed listing. So an update
/// can be passed on by anyone who has it, and nobody can pass on anything else.
enum BuildInfo {
    /// When this build was made, in seconds since 1970, which `build.sh` writes into the bundle's version. Later is
    /// newer. Zero for something not built by it.
    static let number: UInt32 = UInt32((Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "") ?? 0

    /// The public half of the key builds are signed with.
    static var publicKey: Data { Data(base64Encoded: UpdateKey.publicKey) ?? Data() }

    /// A short name for that key, to read out and compare: the start of its hash, in four groups. Every copy of the
    /// game from the same maker shows the same one. A copy that shows another takes its updates from someone else.
    static var keyFingerprint: String {
        let hash = SHA256.hash(data: publicKey).prefix(8).map { String(format: "%02X", $0) }
        return stride(from: 0, to: 8, by: 2).map { hash[$0] + hash[$0 + 1] }.joined(separator: "-")
    }
}

/// One file of an app: where it is in the bundle, how big, whether it can be run, and the SHA-256 of what is in it.
struct BundleFile: Equatable {
    var path: String
    var size: UInt64
    var executable: Bool
    var hash: Data
}

/// Every file of an app, in a fixed order, and one number that stands for them all.
struct BundleListing: Equatable {
    var files: [BundleFile]

    enum Problem: Error { case link(String), unreadable(String) }

    /// Where an app carries the signature of its own listing. An app's seal covers every file in it, so a signature
    /// of the finished app could not be one of them, but for this: the seal's own rules leave out a file of this
    /// name in a language folder, which tools were once expected to rewrite. It is left out of the listing too. So
    /// every copy of the game has the signature with it, however it was installed, and can pass the build on.
    static let signaturePath = "Contents/Resources/en.lproj/locversion.plist"

    /// Reads and hashes every file under `bundle`. An app with a link in it is refused: this one has none, and a
    /// link is a way to write outside the bundle.
    static func read(_ bundle: URL) throws -> BundleListing {
        let fm = FileManager.default
        let root = bundle.path
        var found: [(path: String, size: UInt64, executable: Bool)] = []
        for path in try fm.subpathsOfDirectory(atPath: root) where path != signaturePath {
            let attributes = try fm.attributesOfItem(atPath: root + "/" + path)
            switch attributes[.type] as? FileAttributeType {
            case .typeRegular?:
                let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
                found.append((path, (attributes[.size] as? NSNumber)?.uint64Value ?? 0, mode & 0o111 != 0))
            case .typeDirectory?:
                break
            default:
                throw Problem.link(path)
            }
        }
        found.sort { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
        var hashes = [Data?](repeating: nil, count: found.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: found.count) { i in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: root + "/" + found[i].path), options: .mappedIfSafe) else { return }
            let hash = Data(SHA256.hash(data: data))
            lock.lock()
            hashes[i] = hash
            lock.unlock()
        }
        var files: [BundleFile] = []
        for (i, f) in found.enumerated() {
            guard let hash = hashes[i] else { throw Problem.unreadable(f.path) }
            files.append(BundleFile(path: f.path, size: f.size, executable: f.executable, hash: hash))
        }
        return BundleListing(files: files)
    }

    /// The SHA-256 of the whole listing: change one byte of one file, or add or drop a file, and it is different.
    var digest: Data {
        var all = SHA256()
        for f in files {
            let name = Array(f.path.utf8)
            var head = Data()
            withUnsafeBytes(of: UInt16(name.count).littleEndian) { head.append(contentsOf: $0) }
            head.append(contentsOf: name)
            withUnsafeBytes(of: f.size.littleEndian) { head.append(contentsOf: $0) }
            head.append(f.executable ? 1 : 0)
            all.update(data: head)
            all.update(data: f.hash)
        }
        return Data(all.finalize())
    }

    var totalBytes: UInt64 { files.reduce(0) { $0 + $1.size } }

    /// Whether a path from someone else's listing is one a bundle may hold: inside it, and nowhere else.
    static func isSafe(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count < 400, !path.hasPrefix("/"), path.hasPrefix("Contents/") else { return false }
        return !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0 == "." || $0.isEmpty }
    }
}

/// A build's number and listing digest, signed by the key that made it.
struct BuildSignature: Equatable {
    var build: UInt32
    var digest: Data
    var signature: Data

    static let size = 4 + 32 + 64

    private static func message(build: UInt32, digest: Data) -> Data {
        var m = Data("Slipstream build, signed listing 1".utf8)
        withUnsafeBytes(of: build.littleEndian) { m.append(contentsOf: $0) }
        m.append(digest)
        return m
    }

    init(build: UInt32, digest: Data, privateKey: Data) throws {
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: privateKey)
        self.build = build
        self.digest = digest
        signature = try key.signature(for: BuildSignature.message(build: build, digest: digest))
    }

    init?(_ data: Data) {
        guard data.count == BuildSignature.size else { return nil }
        let bytes = [UInt8](data)
        build = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        digest = Data(bytes[4..<36])
        signature = Data(bytes[36..<100])
    }

    var encoded: Data {
        var d = Data()
        withUnsafeBytes(of: build.littleEndian) { d.append(contentsOf: $0) }
        d.append(digest)
        d.append(signature)
        return d
    }

    /// Whether the holder of the private half of `publicKey` signed this build number and digest together.
    func isValid(publicKey: Data) -> Bool {
        guard digest.count == 32, signature.count == 64, let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else { return false }
        return key.isValidSignature(signature, for: BuildSignature.message(build: build, digest: digest))
    }
}

/// Where the key is kept, and signatures: each app carries its own (`BundleListing.signaturePath`), and a copy of
/// every one this Mac has made or been given is kept beside the key.
enum UpdateStore {
    static var directory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("Slipstream", isDirectory: true)
    }
    /// The private key, on the one Mac that makes builds. Never sent anywhere.
    static var keyURL: URL { directory.appendingPathComponent("update-signing.key") }
    static var staging: URL { directory.appendingPathComponent("Update", isDirectory: true) }

    private static func url(for digest: Data, in directory: URL) -> URL {
        directory.appendingPathComponent("Builds", isDirectory: true)
            .appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined() + ".sig")
    }

    /// The signature for the build with this digest, if this Mac made it or was given it.
    static func signature(for digest: Data, in directory: URL = UpdateStore.directory) -> BuildSignature? {
        (try? Data(contentsOf: url(for: digest, in: directory))).flatMap(BuildSignature.init)
    }

    static func save(_ s: BuildSignature, in directory: URL = UpdateStore.directory) {
        let to = url(for: s.digest, in: directory)
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? s.encoded.write(to: to, options: .atomic)
    }

    /// The signature an app carries of itself, if it has one. Whether it is worth anything is for whoever reads it.
    static func carried(by bundle: URL) -> BuildSignature? {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent(BundleListing.signaturePath)),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return (list["SlipstreamBuildSignature"] as? Data).flatMap(BuildSignature.init)
    }

    /// Puts a signature into the app it is for.
    @discardableResult
    static func carry(_ s: BuildSignature, in bundle: URL) -> Bool {
        let to = bundle.appendingPathComponent(BundleListing.signaturePath)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: ["SlipstreamBuildSignature": s.encoded], format: .xml, options: 0) else { return false }
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: to, options: .atomic)) != nil
    }

    /// Signs the app at `bundle` with this Mac's key, puts the signature in it and keeps a copy. For
    /// `Strike --sign-build`.
    static func sign(_ bundle: URL, build: UInt32, key: URL = UpdateStore.keyURL) throws -> BuildSignature {
        guard let text = try? String(contentsOf: key, encoding: .utf8),
              let secret = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let signature = try BuildSignature(build: build, digest: BundleListing.read(bundle).digest, privateKey: secret)
        guard carry(signature, in: bundle) else { throw CocoaError(.fileWriteUnknown) }
        save(signature)
        return signature
    }
}

/// Packets for updating. They have their own mark and their own version, which never changes, because they are how
/// two games that cannot otherwise understand each other talk.
enum UpdateWire {
    static let magic: UInt32 = 0x5552_5453
    static let version: UInt8 = 1
    /// Bytes of a file in one packet.
    static let chunk = 1200
    /// Chunks asked for at once.
    static let run = 64

    enum Kind: UInt8 { case notice = 1, listRequest, list, chunkRequest, chunk }

    static func writer(_ kind: Kind) -> Data {
        var d = Data()
        withUnsafeBytes(of: magic.littleEndian) { d.append(contentsOf: $0) }
        d.append(version)
        d.append(kind.rawValue)
        return d
    }

    static func u32(_ v: UInt32, into d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    static func u64(_ v: UInt64, into d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }

    /// The kind of an update packet, with a reader left at what follows the header.
    static func open(_ data: Data) -> (kind: Kind, reader: ByteReader)? {
        var r = ByteReader(data)
        guard r.u32() == magic, r.u8() == version, let kind = Kind(rawValue: r.u8()), r.ok else { return nil }
        return (kind, r)
    }

    /// A packet of the game itself, from a build that speaks another version of it.
    static func isFromAnotherVersion(_ data: Data) -> Bool {
        var r = ByteReader(data)
        return r.u32() == NetProtocol.magic && r.u8() != NetProtocol.version && r.ok
    }

    static func u64(_ r: inout ByteReader) -> UInt64 {
        let low = UInt64(r.u32())
        return low | UInt64(r.u32()) << 32
    }
}

/// What a host says of its own build to anyone who arrives.
struct UpdateNotice: Equatable {
    var netVersion: UInt8 = NetProtocol.version
    var build: UInt32 = 0
    /// Nil from a host with no signature for its build: it can play, but has nothing it can prove to hand over.
    var signature: BuildSignature?
    var fileCount: UInt32 = 0
    var totalBytes: UInt64 = 0

    var encoded: Data {
        var d = UpdateWire.writer(.notice)
        d.append(netVersion)
        UpdateWire.u32(build, into: &d)
        d.append(signature == nil ? 0 : 1)
        d.append(signature?.encoded ?? Data(count: BuildSignature.size))
        UpdateWire.u32(fileCount, into: &d)
        UpdateWire.u64(totalBytes, into: &d)
        return d
    }

    init() {}

    init?(_ r: inout ByteReader) {
        netVersion = r.u8()
        build = r.u32()
        let signed = r.u8() != 0
        let s = r.data(BuildSignature.size)
        fileCount = r.u32()
        totalBytes = UpdateWire.u64(&r)
        guard r.ok else { return nil }
        signature = signed ? BuildSignature(s) : nil
    }
}

/// The host's side: says what build it is, and hands over the files someone lacks.
final class UpdateServer {
    private let bundle: URL
    private let build: UInt32
    private let store: URL
    private let publicKey: Data
    private let lock = NSLock()
    private var listing: BundleListing?
    private var signature: BuildSignature?
    private var started = false
    private var noticeAt: [Int: Double] = [:]
    /// The few files being read from just now, by their place in the listing.
    private var open: [(index: Int, data: Data)] = []
    private(set) var bytesSent: UInt64 = 0
    private var lastSent = -Double.infinity

    /// Test only: hands out whatever signature the app carries without checking it is for this app, as a host that
    /// meant harm would.
    var handsOutAnything = false

    init(bundle: URL = Bundle.main.bundleURL, build: UInt32 = BuildInfo.number, store: URL = UpdateStore.directory, publicKey: Data = BuildInfo.publicKey) {
        self.bundle = bundle
        self.build = build
        self.store = store
        self.publicKey = publicKey
    }

    /// Reads this build's listing and finds its signature, off the main thread: hashing the app takes a second.
    func prepare() {
        lock.lock()
        let already = started
        started = true
        lock.unlock()
        guard !already else { return }
        DispatchQueue.global(qos: .utility).async { [self] in
            guard let l = try? BundleListing.read(bundle) else { return }
            var s = UpdateStore.carried(by: bundle) ?? UpdateStore.signature(for: l.digest, in: store)
            // One for another app or another build, or by another key, is no use to anyone.
            if let found = s, !handsOutAnything, found.digest != l.digest || found.build != build || !found.isValid(publicKey: publicKey) { s = nil }
            lock.lock()
            listing = l
            signature = s
            lock.unlock()
        }
    }

    private var ready: (listing: BundleListing, signature: BuildSignature?)? {
        lock.lock()
        defer { lock.unlock() }
        return listing.map { ($0, signature) }
    }

    /// Whether this host has a build it can prove and so pass on.
    var canUpdateOthers: Bool { ready?.signature != nil }

    /// Whether a file went out in the last couple of seconds: someone is updating from this host.
    func isSending(now: Double) -> Bool { now - lastSent < 2 }

    /// Tells `peer` what build this is, at most once a second, once the listing has been read.
    func greet(_ peer: Int, now: Double, send: (Data) -> Void) {
        guard let r = ready, now - (noticeAt[peer] ?? -10) >= 1 else { return }
        noticeAt[peer] = now
        var n = UpdateNotice()
        n.build = build
        n.signature = r.signature
        n.fileCount = UInt32(r.listing.files.count)
        n.totalBytes = r.listing.totalBytes
        send(n.encoded)
    }

    /// Whether `peer` has been told what build this is.
    func hasGreeted(_ peer: Int) -> Bool { noticeAt[peer] != nil }

    /// Something the game could not read: a game of another version saying hello, or a request for the update.
    func handle(_ data: Data, from peer: Int, now: Double, send: (Data) -> Void) {
        if UpdateWire.isFromAnotherVersion(data) {
            greet(peer, now: now, send: send)
            return
        }
        guard var (kind, r) = UpdateWire.open(data), let have = ready, have.signature != nil else { return }
        let files = have.listing.files
        switch kind {
        case .listRequest:
            let first = Int(r.u32())
            guard r.ok, first < files.count else { return }
            var d = UpdateWire.writer(.list)
            UpdateWire.u32(UInt32(first), into: &d)
            var body = Data()
            var count: UInt8 = 0
            for f in files[first...] where count < 255 {
                let name = Array(f.path.utf8)
                if d.count + 1 + body.count + 2 + name.count + 8 + 1 + 32 > NetConfig.maxPacket { break }
                withUnsafeBytes(of: UInt16(name.count).littleEndian) { body.append(contentsOf: $0) }
                body.append(contentsOf: name)
                UpdateWire.u64(f.size, into: &body)
                body.append(f.executable ? 1 : 0)
                body.append(f.hash)
                count += 1
            }
            d.append(count)
            d.append(body)
            send(d)
        case .chunkRequest:
            let index = Int(r.u32()), first = Int(r.u32()), count = Int(r.u16())
            guard r.ok, index < files.count, count <= UpdateWire.run, let contents = contents(of: index, path: files[index].path) else { return }
            for c in first..<(first + count) {
                let from = c * UpdateWire.chunk
                guard from < contents.count else { break }
                var d = UpdateWire.writer(.chunk)
                UpdateWire.u32(UInt32(index), into: &d)
                UpdateWire.u32(UInt32(c), into: &d)
                let piece = contents.subdata(in: from..<Swift.min(from + UpdateWire.chunk, contents.count))
                d.append(piece)
                send(d)
                bytesSent += UInt64(piece.count)
            }
            lastSent = now
        case .notice, .list, .chunk:
            break
        }
    }

    private func contents(of index: Int, path: String) -> Data? {
        if let found = open.first(where: { $0.index == index }) { return found.data }
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent(path), options: .alwaysMapped) else { return nil }
        open.append((index, data))
        if open.count > 6 { open.removeFirst() }
        return data
    }
}

/// The joiner's side: hears what build the host is, and if the player says so, fetches it, checks it and gets it
/// ready to take this app's place.
final class UpdateClient {
    enum State: Equatable {
        /// Nothing to do: the host is this build, or has said nothing.
        case none
        /// The host's build is newer and signed. `needed` is true when the two cannot play together without it.
        case offered(build: UInt32, needed: Bool)
        /// The host is on another build and this game cannot take it: the text says why.
        case refused(String)
        /// Fetching: what it is doing, and how many bytes of how many.
        case working(String, done: UInt64, of: UInt64)
        /// The new app is put together and checked. `install` swaps it in.
        case ready
        case failed(String)
    }

    private(set) var state: State = .none
    private let bundle: URL
    private let build: UInt32
    private let publicKey: Data
    private let workplace: URL
    private let store: URL
    private let checksSeal: Bool

    private var notice: UpdateNotice?
    private enum Step { case idle, readingOwn, listing, laying, fetching, checking, done }
    private var step = Step.idle
    private let lock = NSLock()
    /// What a background job has finished with, picked up by `tick`.
    private var finished: (() -> Void)?

    private var own: [String: BundleFile] = [:]
    private var theirs: [BundleFile] = []
    private var wanted: [Int] = []
    private var total: UInt64 = 0
    private var fetched: UInt64 = 0
    private var askedAt = -Double.infinity
    /// The file being fetched: its place in their listing, what has arrived of it, and which chunks.
    private var current: (index: Int, data: Data, got: [Bool], left: Int)?
    /// The stretch of chunks last asked for.
    private var askedFor: Range<Int>?
    /// When the host was last heard from about the update.
    private var progressAt = 0.0
    private(set) var bytesFetched: UInt64 = 0

    /// The app put together and waiting, once `state` is `.ready`.
    var staged: URL { workplace.appendingPathComponent(bundle.lastPathComponent, isDirectory: true) }

    init(bundle: URL = Bundle.main.bundleURL, build: UInt32 = BuildInfo.number, publicKey: Data = BuildInfo.publicKey,
         workplace: URL = UpdateStore.staging, store: URL = UpdateStore.directory, checksSeal: Bool = true) {
        self.bundle = bundle
        self.build = build
        self.publicKey = publicKey
        self.workplace = workplace
        self.store = store
        self.checksSeal = checksSeal
    }

    /// Fetching or checking: the connection is alive however long the game itself has been quiet.
    var isBusy: Bool {
        if case .working = state { return true }
        return false
    }

    /// Something from the host that is not the game: its notice, or part of the update.
    func handle(_ data: Data, now: Double) {
        guard var (kind, r) = UpdateWire.open(data) else { return }
        switch kind {
        case .notice:
            guard step == .idle, let n = UpdateNotice(&r) else { return }
            hear(n)
        case .list:
            guard step == .listing, let n = notice else { return }
            let first = Int(r.u32()), count = Int(r.u8())
            guard r.ok, first == theirs.count else { return }
            for _ in 0..<count {
                let length = Int(r.u16())
                let name = String(decoding: r.data(length), as: UTF8.self)
                let size = UpdateWire.u64(&r), executable = r.u8() != 0, hash = r.data(32)
                guard r.ok else { return }
                theirs.append(BundleFile(path: name, size: size, executable: executable, hash: hash))
            }
            askedAt = -.infinity
            progressAt = now
            if theirs.count >= Int(n.fileCount) { listed() }
        case .chunk:
            guard step == .fetching, var c = current else { return }
            let index = Int(r.u32()), chunk = Int(r.u32())
            guard r.ok, index == c.index, chunk < c.got.count, !c.got[chunk] else { return }
            let piece = r.data(r.remaining)
            let from = chunk * UpdateWire.chunk
            guard from + piece.count <= c.data.count, piece.count == Swift.min(UpdateWire.chunk, c.data.count - from) else { return }
            c.data.replaceSubrange(from..<(from + piece.count), with: piece)
            c.got[chunk] = true
            c.left -= 1
            current = c
            fetched += UInt64(piece.count)
            bytesFetched += UInt64(piece.count)
            progressAt = now
            state = .working("Downloading", done: fetched, of: total)
            if c.left == 0 { fileArrived() }
        case .listRequest, .chunkRequest:
            break
        }
    }

    private func hear(_ n: UpdateNotice) {
        let needed = n.netVersion != NetProtocol.version
        guard n.build != build || needed else { return }
        if n.build <= build {
            // Only an older host is worth a word; the same build needs nothing.
            if needed { state = .refused("The host's game is older than yours. They can update by joining a game you host.") }
            return
        }
        guard let s = n.signature else {
            if needed { state = .refused("The host's game is newer than yours, but it has no signed update to send. Get the new one from whoever sent you the game.") }
            return
        }
        guard s.build == n.build, s.isValid(publicKey: publicKey) else {
            if needed { state = .refused("The host's game is another version, and not one made by this game's maker. It can't be updated from.") }
            return
        }
        guard n.fileCount > 0, n.fileCount < 50_000, n.totalBytes < 8 << 30 else { return }
        notice = n
        if case .offered = state { return }
        state = .offered(build: n.build, needed: needed)
    }

    /// The player said yes.
    func accept() {
        guard case .offered = state, step == .idle else { return }
        if bundle.path.contains("/AppTranslocation/") {
            state = .failed("Move Strike into your Applications folder and open it from there first: where it is now, it can't be replaced.")
            return
        }
        step = .readingOwn
        state = .working("Looking at this copy", done: 0, of: 0)
        background { [bundle] in
            let mine = try? BundleListing.read(bundle)
            return { [self] in
                guard let mine else { return fail("This copy of the game couldn't be read.") }
                own = Dictionary(mine.files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
                step = .listing
            }
        }
    }

    private func background(_ work: @escaping () -> (() -> Void)) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let then = work()
            lock.lock()
            finished = then
            lock.unlock()
        }
    }

    private func fail(_ why: String) {
        step = .done
        current = nil
        state = .failed(why)
    }

    /// The whole of their listing is here: it must be the one that was signed, and hold nothing unsafe.
    private func listed() {
        guard let n = notice, let s = n.signature else { return }
        guard theirs.count == Int(n.fileCount), BundleListing(files: theirs).digest == s.digest else {
            return fail("What the host says is in its game doesn't match what was signed.")
        }
        guard theirs.allSatisfy({ BundleListing.isSafe($0.path) && $0.hash.count == 32 }) else {
            return fail("The host's game lists a file that doesn't belong in it.")
        }
        wanted = theirs.indices.filter { own[theirs[$0].path]?.hash != theirs[$0].hash }
        total = wanted.reduce(0) { $0 + theirs[$1].size }
        fetched = 0
        step = .laying
        state = .working("Getting ready", done: 0, of: total)
        let keep = Set(theirs.map(\.path)), drop = own.keys.filter { !keep.contains($0) }
        background { [bundle, workplace, staged] in
            let fm = FileManager.default
            var problem: String?
            do {
                try? fm.removeItem(at: workplace)
                try fm.createDirectory(at: workplace, withIntermediateDirectories: true)
                // A copy of this app to change: on the same disk it shares the files that stay the same.
                try fm.copyItem(at: bundle, to: staged)
                for path in drop { try? fm.removeItem(at: staged.appendingPathComponent(path)) }
            } catch {
                problem = "Couldn't make room for the update: \(error.localizedDescription)"
            }
            return { [self] in
                if let problem { return fail(problem) }
                step = .fetching
                nextFile()
            }
        }
    }

    private func nextFile() {
        while let index = wanted.first {
            let f = theirs[index]
            if f.size == 0 {
                wanted.removeFirst()
                guard write(Data(), for: f) else { return fail("Couldn't write \(f.path).") }
                continue
            }
            guard f.size < 1 << 31 else { return fail("\(f.path) is too big to fetch.") }
            let chunks = (Int(f.size) + UpdateWire.chunk - 1) / UpdateWire.chunk
            current = (index, Data(count: Int(f.size)), [Bool](repeating: false, count: chunks), chunks)
            askedFor = nil
            return
        }
        current = nil
        check()
    }

    private func fileArrived() {
        guard let c = current else { return }
        let f = theirs[c.index]
        guard Data(SHA256.hash(data: c.data)) == f.hash else { return fail("\(f.path) arrived damaged.") }
        guard write(c.data, for: f) else { return fail("Couldn't write \(f.path).") }
        wanted.removeFirst()
        nextFile()
    }

    private func write(_ data: Data, for f: BundleFile) -> Bool {
        let to = staged.appendingPathComponent(f.path)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: to)
            try data.write(to: to)
            return true
        } catch {
            return false
        }
    }

    /// Everything is in place. The app as it now stands must add up to the signed listing, file for file, and its
    /// own seal must hold, or macOS would not run it.
    private func check() {
        guard let s = notice?.signature else { return }
        step = .checking
        state = .working("Checking", done: total, of: total)
        let files = theirs
        background { [staged, store, checksSeal] in
            let fm = FileManager.default
            for f in files {
                try? fm.setAttributes([.posixPermissions: f.executable ? 0o755 : 0o644], ofItemAtPath: staged.appendingPathComponent(f.path).path)
            }
            // The new app carries its signature, as this one did: whoever has it can pass it on.
            UpdateStore.carry(s, in: staged)
            var problem: String?
            if (try? BundleListing.read(staged))?.digest != s.digest {
                problem = "The update didn't come out as the one that was signed."
            } else if checksSeal && !UpdateClient.sealHolds(staged) {
                problem = "The update's own seal is broken."
            } else {
                UpdateStore.save(s, in: store)
            }
            return { [self] in
                if let problem {
                    try? fm.removeItem(at: staged)
                    return fail(problem)
                }
                step = .done
                state = .ready
            }
        }
    }

    /// Whether macOS takes the app's code signature as whole: every file as it was when it was signed.
    static func sealHolds(_ bundle: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    /// Asks the host for what is wanted next, and asks again if nothing has come.
    func tick(now: Double, send: (Data) -> Void) {
        lock.lock()
        let then = finished
        finished = nil
        lock.unlock()
        then?()
        guard step == .listing || step == .fetching else { return }
        if progressAt == 0 { progressAt = now }
        if now - progressAt > 20 { return fail("The host stopped answering.") }
        if step == .listing {
            guard now - askedAt > 0.3 else { return }
            askedAt = now
            var d = UpdateWire.writer(.listRequest)
            UpdateWire.u32(UInt32(theirs.count), into: &d)
            send(d)
            state = .working("Asking what's new", done: 0, of: 0)
        } else if let c = current {
            // The next stretch of what is missing, once the last one asked for is all here or has had long enough.
            let arrived = askedFor.map { c.got[$0].allSatisfy { $0 } } ?? true
            guard arrived || now - askedAt > 0.12, let first = c.got.firstIndex(of: false) else { return }
            let stretch = first..<Swift.min(first + UpdateWire.run, c.got.count)
            askedFor = stretch
            askedAt = now
            var d = UpdateWire.writer(.chunkRequest)
            UpdateWire.u32(UInt32(c.index), into: &d)
            UpdateWire.u32(UInt32(first), into: &d)
            withUnsafeBytes(of: UInt16(stretch.count).littleEndian) { d.append(contentsOf: $0) }
            send(d)
        }
    }

    /// Puts the new app where this one is, keeping this one beside the staging folder in case it is wanted back.
    static func install(staged: URL, over current: URL, keeping previous: URL) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: previous)
        try fm.createDirectory(at: previous.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: current, to: previous)
        do {
            try fm.moveItem(at: staged, to: current)
        } catch {
            try? fm.moveItem(at: previous, to: current)
            throw error
        }
    }

    /// Starts the app at `app` as a new copy of the game, which rejoins `address` if there is one.
    static func relaunch(_ app: URL, joining address: String?) {
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-n", app.path] + (address.map { ["--args", "--join-after-update", $0] } ?? [])
        try? open.run()
    }

    /// The game is called Water. A copy installed before the rename is still `Slipstream.app` on disk, and an update
    /// from a host is swapped in under the name the old copy had; so when the game quits, it takes the new name itself.
    /// Only a copy in an Applications folder (never a build in the project or a copy being made), still the build that
    /// is quitting (not one an update has just swapped in under it), with no other copy running from it and nothing
    /// called Water beside it. Moved whole within its folder, it keeps its place in the Dock. Where it went, if it did.
    static let oldName = "Slipstream.app", newName = "Water.app"
    static func takeNewName(_ bundle: URL, build: UInt32, othersRunning: Bool) -> URL? {
        let folder = bundle.deletingLastPathComponent()
        guard bundle.lastPathComponent == oldName, folder.lastPathComponent == "Applications", !othersRunning, build != 0,
              let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              (info["CFBundleVersion"] as? String).flatMap(UInt32.init) == build else { return nil }
        let to = folder.appendingPathComponent(newName, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: to.path), (try? FileManager.default.moveItem(at: bundle, to: to)) != nil else { return nil }
        return to
    }
}
