import Foundation
import CryptoKit
import QuartzCore

/// `Strike --update-test`: updates one app from another over a real UDP socket on loopback, with packets lost on
/// the way, and tries what a host that is not to be trusted might send. It makes its own apps and its own keys in
/// a temporary folder and touches nothing else. Run from inside the built app, it also updates a spoiled copy of
/// that app back to itself and checks that macOS takes the result as whole.
enum UpdateTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("strike-update-test-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? fm.removeItem(at: root)
        defer { try? fm.removeItem(at: root) }

        func bytes(_ count: Int, _ seed: UInt64) -> Data {
            var g = SeededGenerator(seed: seed)
            var d = Data(capacity: count)
            while d.count < count { withUnsafeBytes(of: g.next()) { d.append(contentsOf: $0.prefix(count - d.count)) } }
            return d
        }
        /// An app made of the given files; those named in `runnable` can be run.
        func app(_ place: String, _ files: [String: Data], runnable: Set<String> = ["Contents/MacOS/Strike"]) -> URL {
            let at = root.appendingPathComponent(place, isDirectory: true).appendingPathComponent("Strike.app", isDirectory: true)
            for (path, data) in files {
                let to = at.appendingPathComponent(path)
                try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                fm.createFile(atPath: to.path, contents: data, attributes: [.posixPermissions: runnable.contains(path) ? 0o755 : 0o644])
            }
            return at
        }

        // Listings and signatures ---------------------------------------------------------------
        let same = bytes(2_000_000, 1)
        let newFiles: [String: Data] = [
            "Contents/MacOS/Strike": bytes(300_000, 2),
            "Contents/Info.plist": Data("the new one".utf8),
            "Contents/Resources/Assets/same.bin": same,
            "Contents/Resources/Assets/changed.bin": bytes(500_000, 3),
            "Contents/Resources/Assets/models/added.bin": bytes(700_000, 4),
            "Contents/Resources/empty.txt": Data(),
        ]
        let oldFiles: [String: Data] = [
            "Contents/MacOS/Strike": bytes(280_000, 5),
            "Contents/Info.plist": Data("the old one".utf8),
            "Contents/Resources/Assets/same.bin": same,
            "Contents/Resources/Assets/changed.bin": bytes(500_000, 6),
            "Contents/Resources/Assets/gone.bin": bytes(100_000, 7),
        ]
        let hostApp = app("host", newFiles), joinerApp = app("joiner", oldFiles)
        guard let listing = try? BundleListing.read(hostApp), let again = try? BundleListing.read(hostApp) else {
            check("an app can be listed", false)
            return false
        }
        check("an app's listing has every file, and comes out the same each time", listing.files.count == 6 && listing.digest == again.digest && listing.totalBytes == 3_500_011, "\(listing.totalBytes) bytes")
        check("the file that runs is marked so", listing.files.first { $0.path == "Contents/MacOS/Strike" }?.executable == true && listing.files.filter(\.executable).count == 1)
        var altered = listing
        altered.files[2].hash[5] ^= 1
        var unmarked = listing
        unmarked.files[1].executable.toggle()
        check("one byte's difference, or one mark's, is a different listing", altered.digest != listing.digest && unmarked.digest != listing.digest)
        check("only paths inside an app are safe to write", BundleListing.isSafe("Contents/Resources/a/b.png") && !BundleListing.isSafe("../Strike.app/Contents/x")
              && !BundleListing.isSafe("/etc/passwd") && !BundleListing.isSafe("Contents/../../x") && !BundleListing.isSafe("Library/x") && !BundleListing.isSafe(""))
        let link = app("linked", ["Contents/Info.plist": Data("x".utf8)])
        try? fm.createSymbolicLink(at: link.appendingPathComponent("Contents/escape"), withDestinationURL: URL(fileURLWithPath: "/tmp"))
        check("an app with a link in it is refused", (try? BundleListing.read(link)) == nil)

        let maker = Curve25519.Signing.PrivateKey(), stranger = Curve25519.Signing.PrivateKey()
        let makerKey = maker.publicKey.rawRepresentation
        guard let signed = try? BuildSignature(build: 200, digest: listing.digest, privateKey: maker.rawRepresentation),
              let forged = try? BuildSignature(build: 200, digest: listing.digest, privateKey: stranger.rawRepresentation) else {
            check("a build can be signed", false)
            return false
        }
        check("the maker's signature is taken, and survives being sent", signed.isValid(publicKey: makerKey) && BuildSignature(signed.encoded) == signed && signed.encoded.count == BuildSignature.size)
        check("a stranger's is not", !forged.isValid(publicKey: makerKey))
        let shortName = BuildInfo.keyFingerprint
        check("this game's key has a short name to compare by, four groups of four", shortName.count == 19 && shortName.split(separator: "-").count == 4 && shortName == BuildInfo.keyFingerprint, shortName)
        var renumbered = signed
        renumbered.build = 999
        var redirected = signed
        redirected.digest = altered.digest
        check("nor the maker's with the build number or the listing changed", !renumbered.isValid(publicKey: makerKey) && !redirected.isValid(publicKey: makerKey))

        // An update over a real socket, with one packet in ten lost each way --------------------------
        /// A host with `hostApp` and a joiner with `joinerApp`, left to it until the update is ready or has failed.
        func update(from hostApp: URL, build: UInt32, store: URL, to joinerApp: URL, joinerBuild: UInt32, key: Data, name: String, loss: Double,
                    checksSeal: Bool = false, cheats: Bool = false, seconds: Double = 60) -> (client: UpdateClient, server: UpdateServer, seconds: Double) {
            let server = NetServer(), updates = UpdateServer(bundle: hostApp, build: build, store: store, publicKey: key)
            updates.handsOutAnything = cheats
            server.simulatedLoss = loss
            server.start(port: 0, advertise: nil)
            updates.prepare()
            let started = CACurrentMediaTime()
            while server.boundPort == 0 && CACurrentMediaTime() - started < 3 { usleep(2000) }
            let joiner = UpdateClient(bundle: joinerApp, build: joinerBuild, publicKey: key, workplace: root.appendingPathComponent("work-\(name)"),
                                      store: root.appendingPathComponent("kept-\(name)"), checksSeal: checksSeal)
            guard let client = NetClient(host: "127.0.0.1", port: server.boundPort) else { return (joiner, updates, 0) }
            client.simulatedLoss = loss
            client.start()
            // What an older game says on arriving: this game's hello, in the version before.
            var hello = Data()
            withUnsafeBytes(of: NetProtocol.magic.littleEndian) { hello.append(contentsOf: $0) }
            hello.append(NetProtocol.version &- 1)
            hello.append(NetProtocol.Kind.hello.rawValue)
            var saidAt = -1.0
            while CACurrentMediaTime() - started < seconds {
                let now = CACurrentMediaTime()
                for e in server.drain() {
                    if case let .data(peer, d) = e { updates.handle(d, from: peer, now: now) { server.send($0, to: peer) } }
                }
                for d in client.drain() { joiner.handle(d, now: now) }
                if joiner.state == .none, now - saidAt > 0.2 {
                    saidAt = now
                    client.send(hello)
                }
                if case .offered = joiner.state { joiner.accept() }
                joiner.tick(now: now) { client.send($0) }
                if joiner.state == .ready { break }
                if case .failed = joiner.state { break }
                if case .refused = joiner.state { break }
                usleep(1000)
            }
            client.stop()
            server.stop()
            return (joiner, updates, CACurrentMediaTime() - started)
        }

        // The host's app carries its signature inside it, where neither the listing nor the seal counts it.
        let hostStore = root.appendingPathComponent("host-store")
        UpdateStore.carry(signed, in: hostApp)
        check("an app carries its own signature without that changing what it adds up to", UpdateStore.carried(by: hostApp) == signed && (try? BundleListing.read(hostApp))?.digest == listing.digest)
        let went = update(from: hostApp, build: 200, store: hostStore, to: joinerApp, joinerBuild: 100, key: makerKey, name: "plain", loss: 0.1)
        let staged = went.client.staged
        check("an older game is offered the host's build, takes it, and has it ready", went.client.state == .ready, "\(went.client.state) after \(String(format: "%.1f", went.seconds)) s")
        check("what it put together is the host's app, file for file", (try? BundleListing.read(staged))?.digest == listing.digest)
        check("the file that was the same was not fetched again", went.client.bytesFetched == 1_500_011 && went.server.bytesSent >= went.client.bytesFetched,
              "\(went.client.bytesFetched) bytes fetched of \(listing.totalBytes), \(went.server.bytesSent) sent")
        check("a file the new build has dropped is gone, and one it added is there", !fm.fileExists(atPath: staged.appendingPathComponent("Contents/Resources/Assets/gone.bin").path)
              && fm.fileExists(atPath: staged.appendingPathComponent("Contents/Resources/Assets/models/added.bin").path)
              && fm.fileExists(atPath: staged.appendingPathComponent("Contents/Resources/empty.txt").path))
        check("the file that runs can still be run", fm.isExecutableFile(atPath: staged.appendingPathComponent("Contents/MacOS/Strike").path))
        check("the joiner's own app is untouched until it is swapped", (try? Data(contentsOf: joinerApp.appendingPathComponent("Contents/Info.plist"))) == Data("the old one".utf8))
        check("the new app carries the signature too", UpdateStore.carried(by: staged) == signed && UpdateStore.signature(for: listing.digest, in: root.appendingPathComponent("kept-plain")) == signed)
        let previous = root.appendingPathComponent("previous/Strike.app")
        let swapped: Bool = { do { try UpdateClient.install(staged: staged, over: joinerApp, keeping: previous); return true } catch { return false } }()
        check("swapped in, the joiner's app is the new one and the old is kept aside", swapped && (try? BundleListing.read(joinerApp))?.digest == listing.digest
              && (try? Data(contentsOf: previous.appendingPathComponent("Contents/Info.plist"))) == Data("the old one".utf8) && !fm.fileExists(atPath: staged.path))

        // Passed on: the joiner, now up to date, hosts for a third who is not. It has nothing but its app.
        let third = update(from: joinerApp, build: 200, store: root.appendingPathComponent("nothing-kept"), to: app("third", oldFiles), joinerBuild: 100, key: makerKey, name: "third", loss: 0.05)
        check("anyone who has the build can host it for someone who hasn't", third.client.state == .ready && (try? BundleListing.read(third.client.staged))?.digest == listing.digest
              && UpdateStore.carried(by: third.client.staged) == signed, "\(third.client.state)")

        // What is refused ---------------------------------------------------------------------
        func hears(_ change: (inout UpdateNotice) -> Void, build: UInt32 = 100) -> UpdateClient.State {
            var n = UpdateNotice()
            n.netVersion = NetProtocol.version &+ 1
            n.build = 200
            n.signature = signed
            n.fileCount = 6
            n.totalBytes = 3_500_011
            change(&n)
            let joiner = UpdateClient(bundle: joinerApp, build: build, publicKey: makerKey, workplace: root.appendingPathComponent("unused"), store: root.appendingPathComponent("unused-store"), checksSeal: false)
            joiner.handle(n.encoded, now: 0)
            return joiner.state
        }
        func refused(_ s: UpdateClient.State) -> Bool { if case .refused = s { return true } else { return false } }
        check("a newer host on another version is an update that is needed", hears { _ in } == .offered(build: 200, needed: true))
        check("a newer build of the same version is one that can wait", hears { $0.netVersion = NetProtocol.version } == .offered(build: 200, needed: false))
        check("the same build is nothing to speak of", hears({ $0.netVersion = NetProtocol.version }, build: 200) == .none)
        check("a build signed by a stranger is refused", refused(hears { $0.signature = forged }))
        check("one with no signature is refused", refused(hears { $0.signature = nil }))
        check("one whose number is not the number that was signed is refused", refused(hears { $0.build = 300 }))
        check("an older host is not updated from", refused(hears({ _ in }, build: 500)))
        // A host that has the maker's signature but hands over something else.
        let spoiled = app("spoiled", newFiles.merging(["Contents/MacOS/Strike": bytes(300_000, 99)]) { _, new in new })
        UpdateStore.carry(signed, in: spoiled)
        let honest = update(from: spoiled, build: 200, store: root.appendingPathComponent("spoiled-store"), to: app("bystander", oldFiles), joinerBuild: 100, key: makerKey, name: "honest", loss: 0, seconds: 3)
        check("a changed app doesn't offer the signature it carries: it is no longer for that app", honest.server.canUpdateOthers == false && honest.client.bytesFetched == 0)
        let cheated = update(from: spoiled, build: 200, store: root.appendingPathComponent("spoiled-store"), to: app("victim", oldFiles), joinerBuild: 100, key: makerKey, name: "spoiled", loss: 0, cheats: true)
        var saidNo = false
        if case .failed = cheated.client.state { saidNo = true }
        check("a host that holds the maker's signature but sends another app gets nowhere", saidNo && cheated.client.bytesFetched == 0, "\(cheated.client.state)")

        // This very app ---------------------------------------------------------------------------
        let me = Bundle.main.bundleURL
        if me.pathExtension == "app", let mine = try? BundleListing.read(me), let own = UpdateStore.carried(by: me), own.digest == mine.digest, own.isValid(publicKey: BuildInfo.publicKey) {
            let copy = root.appendingPathComponent("real/Strike.app")
            try? fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: me, to: copy)
            // An older copy: a shader changed, a picture missing, the program itself different, and a file the new one hasn't got.
            try? Data("// an older shader".utf8).write(to: copy.appendingPathComponent("Contents/Resources/Shaders.msl"))
            if let picture = mine.files.first(where: { $0.path.hasSuffix(".jpg") }) { try? fm.removeItem(at: copy.appendingPathComponent(picture.path)) }
            try? Data("left over".utf8).write(to: copy.appendingPathComponent("Contents/Resources/leftover.txt"))
            // (The program is Slipstream's, whatever the app is called.)
            let programPath = "Contents/MacOS/" + (Bundle.main.executableURL?.lastPathComponent ?? "Slipstream")
            if let program = fm.contents(atPath: copy.appendingPathComponent(programPath).path) {
                try? (program + Data("x".utf8)).write(to: copy.appendingPathComponent(programPath))
            }
            check("a spoiled copy of this app is not whole", !UpdateClient.sealHolds(copy) && UpdateClient.sealHolds(me))
            let real = update(from: me, build: own.build, store: UpdateStore.directory, to: copy, joinerBuild: own.build - 1, key: BuildInfo.publicKey, name: "real", loss: 0.02, checksSeal: true)
            check("this app updates an older copy of itself", real.client.state == .ready, "\(real.client.state) in \(String(format: "%.1f", real.seconds)) s")
            check("fetching only what differs", real.client.bytesFetched > 1_000_000 && real.client.bytesFetched < mine.totalBytes / 10,
                  String(format: "%.1f MB of %.0f MB", Double(real.client.bytesFetched) / 1e6, Double(mine.totalBytes) / 1e6))
            check("and macOS takes the result as whole, signature and all", UpdateClient.sealHolds(real.client.staged) && (try? BundleListing.read(real.client.staged))?.digest == mine.digest
                  && UpdateStore.carried(by: real.client.staged) == own)
        } else {
            print("SKIP  this app has no signature of its own to test with (it is signed by build.sh)")
        }

        // The new name ----------------------------------------------------------------------------
        /// A copy called Slipstream of build 123, in `folder`, and what else is in there.
        func oldCopy(_ folder: String, also: [String] = []) -> URL {
            let at = root.appendingPathComponent("names/\(folder)", isDirectory: true)
            try? fm.removeItem(at: at)
            for other in also { try? fm.createDirectory(at: at.appendingPathComponent(other), withIntermediateDirectories: true) }
            let app = at.appendingPathComponent(UpdateClient.oldName, isDirectory: true)
            try? fm.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
            (["CFBundleVersion": "123"] as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
            fm.createFile(atPath: app.appendingPathComponent("Contents/MacOS/Slipstream").path, contents: Data("program".utf8))
            return app
        }
        let quitting = oldCopy("a/Applications")
        let renamed = UpdateClient.takeNewName(quitting, build: 123, othersRunning: false)
        check("quitting, a copy still called Slipstream in Applications is called Water from then on, all of it",
              renamed?.lastPathComponent == UpdateClient.newName && !fm.fileExists(atPath: quitting.path)
              && fm.contents(atPath: renamed!.appendingPathComponent("Contents/MacOS/Slipstream").path) == Data("program".utf8))
        let swappedIn = oldCopy("b/Applications"), running = oldCopy("c/Applications"), built = oldCopy("d/Release")
        let crowded = oldCopy("e/Applications", also: [UpdateClient.newName])
        check("but not one an update has just put in its place, one another copy is running from, a build in the project, or with a Water beside it",
              UpdateClient.takeNewName(swappedIn, build: 122, othersRunning: false) == nil && UpdateClient.takeNewName(running, build: 123, othersRunning: true) == nil
              && UpdateClient.takeNewName(built, build: 123, othersRunning: false) == nil && UpdateClient.takeNewName(crowded, build: 123, othersRunning: false) == nil
              && [swappedIn, running, built, crowded].allSatisfy { fm.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path) })
        let named = oldCopy("f/Applications")
        let water = named.deletingLastPathComponent().appendingPathComponent(UpdateClient.newName)
        try? fm.moveItem(at: named, to: water)
        check("and a copy already called Water stays as it is", UpdateClient.takeNewName(water, build: 123, othersRunning: false) == nil && fm.fileExists(atPath: water.path))

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
