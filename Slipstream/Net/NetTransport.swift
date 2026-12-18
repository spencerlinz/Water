import Foundation
import Network
import QuartzCore

/// UDP plumbing on Network.framework. Everything here runs on one private queue; received datagrams wait in a
/// locked inbox until the game drains them once per frame on the main thread.
enum NetConfig {
    static let serviceType = "_slipstream._udp"
    static let defaultPort: UInt16 = 27787
    /// Water's always-on server (`DedicatedServer`): its name on Bonjour, and where it is from the internet (the maker's
    /// connection, its router forwarding `defaultPort`). Multiplayer's JOIN WATER SERVER goes there.
    static let serverName = "WATER SERVER"
    static let serverAddress = "70.114.160.185"
    static let maxPacket = 1400
    /// The most a UDP datagram can carry in one Wi-Fi or Ethernet frame (1,500 bytes less the IP and UDP headers). One
    /// bigger goes in pieces, and losing any piece loses all of it.
    static let unfragmented = 1472
}

/// Test only: a worse network than the real one, for one direction of a link. With only `delay`, each packet takes it
/// give or take 30%, so they pass each other. With `jitter` too, the way the internet is: a steady `delay`, plus an
/// extra that is usually small and now and then several times `jitter` (which is its average), with packets kept in
/// order, so one held up holds up those behind it.
struct LinkSimulation {
    var loss = 0.0
    var delay = 0.0
    var jitter = 0.0
    private var lastDue = 0.0

    var isOn: Bool { loss > 0 || delay > 0 || jitter > 0 }

    /// How long from now this packet takes, or nil when it is lost.
    mutating func wait(now: Double) -> Double? {
        if loss > 0 && Double.random(in: 0...1) < loss { return nil }
        guard jitter > 0 else { return delay > 0 ? delay * Double.random(in: 0.7...1.3) : 0 }
        let extra = -log(Double.random(in: 1e-9...1)) * jitter
        let due = Swift.max(now + delay + extra, lastDue)
        lastDue = due
        return due - now
    }
}

/// A game found on the local network.
struct DiscoveredGame: Equatable {
    let name: String
    let endpoint: NWEndpoint
}

/// Listens for players. One NWConnection is created per remote address, which gives each player a stable id.
final class NetServer {
    /// Test only: makes the network worse than it is.
    var link = LinkSimulation()
    var simulatedLoss: Double { get { link.loss } set { link.loss = newValue } }
    var simulatedDelay: Double { get { link.delay } set { link.delay = newValue } }

    enum Event {
        case data(peer: Int, Data)
        case joined(peer: Int)
        case left(peer: Int)
    }

    private let queue = DispatchQueue(label: "strike.net.server")
    private var listener: NWListener?
    private var peers: [Int: NWConnection] = [:]
    private var nextPeer = 1
    private let lock = NSLock()
    private var inbox: [Event] = []
    private(set) var port: UInt16 = 0
    private(set) var failure: String?

    /// With `advertise` nil the server stays off Bonjour (and so needs no Local Network permission on loopback).
    /// `exclusive` keeps the port to this one alone (the always-on server, `DedicatedServer`): a game hosted on this Mac
    /// as well finds it taken and goes on any other port. Without it, a port already taken that way is given up for
    /// any other, and `boundPort` says which.
    func start(port requested: UInt16 = NetConfig.defaultPort, advertise name: String?, exclusive: Bool = false) {
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = !exclusive
        let l: NWListener
        if let p = NWEndpoint.Port(rawValue: requested), let made = try? NWListener(using: params, on: p) {
            l = made
        } else if let made = try? NWListener(using: params) {
            l = made
        } else {
            failure = "Could not open a network port."
            return
        }
        if let name = name {
            l.service = NWListener.Service(name: name, type: NetConfig.serviceType)
        }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.lock.lock()
                self.port = l?.port?.rawValue ?? 0
                self.lock.unlock()
            case .failed(let e):
                print("net: listener failed \(e)")
                if !exclusive, requested != 0, case .posix(let code) = e, code == .EADDRINUSE {
                    // Someone has the port to themselves (the always-on server): any other will do.
                    l?.cancel()
                    self.start(port: 0, advertise: name)
                    return
                }
                self.lock.lock()
                self.failure = "\(e)"
                self.lock.unlock()
            default:
                break
            }
        }
        l.serviceRegistrationUpdateHandler = { change in
            switch change {
            case .add(let endpoint): print("net: advertising \(endpoint)")
            case .remove(let endpoint): print("net: stopped advertising \(endpoint)")
            @unknown default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener = l
        l.start(queue: queue)
    }

    var boundPort: UInt16 {
        lock.lock()
        defer { lock.unlock() }
        return port
    }

    /// Why the port couldn't be opened, if it couldn't.
    var openFailure: String? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }

    private func accept(_ c: NWConnection) {
        // Runs on `queue`, as do the send and receive paths.
        let id = nextPeer
        nextPeer += 1
        peers[id] = c
        push(.joined(peer: id))
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.queue.async {
                    if self?.peers.removeValue(forKey: id) != nil { self?.push(.left(peer: id)) }
                }
            default:
                break
            }
        }
        c.start(queue: queue)
        receive(c, id)
    }

    private func receive(_ c: NWConnection, _ id: Int) {
        c.receiveMessage { [weak self] data, _, _, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty { self.push(.data(peer: id, data)) }
            if error == nil { self.receive(c, id) }
        }
    }

    private func push(_ e: Event) {
        lock.lock()
        inbox.append(e)
        lock.unlock()
    }

    func drain() -> [Event] {
        lock.lock()
        defer {
            inbox.removeAll(keepingCapacity: true)
            lock.unlock()
        }
        return inbox
    }

    /// What has gone out, for the tests: datagrams, bytes, the biggest, and how many were too big for one frame.
    private(set) var sentPackets = 0
    private(set) var sentBytes = 0
    private(set) var largestSent = 0
    private(set) var fragmentedSent = 0

    func send(_ data: Data, to peer: Int) {
        sentPackets += 1
        sentBytes += data.count
        largestSent = Swift.max(largestSent, data.count)
        if data.count > NetConfig.unfragmented { fragmentedSent += 1 }
        let deliver: () -> Void = { [weak self] in
            self?.peers[peer]?.send(content: data, completion: .contentProcessed { _ in })
        }
        if link.isOn {
            guard let wait = link.wait(now: CACurrentMediaTime()) else { return }
            queue.asyncAfter(deadline: .now() + wait, execute: deliver)
        } else {
            queue.async(execute: deliver)
        }
    }

    /// The host decides a silent player has gone, for example after a timeout.
    func drop(_ peer: Int) {
        queue.async { [weak self] in
            // Removing it first stops the cancel handler from reporting the departure a second time.
            if let c = self?.peers.removeValue(forKey: peer) {
                c.cancel()
                self?.push(.left(peer: peer))
            }
        }
    }

    /// Closes once anything already sent has had `delay` seconds to go out.
    func stop(after delay: Double = 0) {
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            peers.values.forEach { $0.cancel() }
            peers.removeAll()
            listener?.cancel()
            listener = nil
        }
    }
}

final class NetClient {
    /// Test only: makes the network worse than it is.
    var link = LinkSimulation()
    var simulatedLoss: Double { get { link.loss } set { link.loss = newValue } }
    var simulatedDelay: Double { get { link.delay } set { link.delay = newValue } }

    private let queue = DispatchQueue(label: "strike.net.client")
    private let connection: NWConnection
    private let lock = NSLock()
    private var inbox: [Data] = []
    private var failed: String?

    init(endpoint: NWEndpoint) {
        connection = NWConnection(to: endpoint, using: .udp)
    }

    convenience init?(host: String, port: UInt16 = NetConfig.defaultPort) {
        guard let p = NWEndpoint.Port(rawValue: port) else { return nil }
        self.init(endpoint: .hostPort(host: NWEndpoint.Host(host), port: p))
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed(let e) = state {
                self?.lock.lock()
                self?.failed = "\(e)"
                self?.lock.unlock()
            }
        }
        connection.start(queue: queue)
        receive()
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.lock.lock()
                self.inbox.append(data)
                self.lock.unlock()
            }
            if error == nil { self.receive() }
        }
    }

    func drain() -> [Data] {
        lock.lock()
        defer {
            inbox.removeAll(keepingCapacity: true)
            lock.unlock()
        }
        return inbox
    }

    var failure: String? {
        lock.lock()
        defer { lock.unlock() }
        return failed
    }

    /// What has gone out, for the tests: the biggest datagram, and how many and how much.
    private(set) var largestSent = 0
    private(set) var sentPackets = 0
    private(set) var sentBytes = 0

    func send(_ data: Data) {
        largestSent = Swift.max(largestSent, data.count)
        sentPackets += 1
        sentBytes += data.count
        if link.isOn {
            guard let wait = link.wait(now: CACurrentMediaTime()) else { return }
            queue.asyncAfter(deadline: .now() + wait) { [connection] in
                connection.send(content: data, completion: .contentProcessed { _ in })
            }
        } else {
            connection.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    /// Closes once anything already sent has had `delay` seconds to go out.
    func stop(after delay: Double = 0) {
        queue.asyncAfter(deadline: .now() + delay) { [connection] in
            connection.cancel()
        }
    }
}

/// Watches the local network for hosted games.
final class NetBrowser {
    private let queue = DispatchQueue(label: "strike.net.browser")
    private var browser: NWBrowser?
    private let lock = NSLock()
    private var found: [DiscoveredGame] = []
    private var problem: String?

    /// Why browsing isn't working, typically macOS's Local Network permission being off.
    var trouble: String? {
        lock.lock()
        defer { lock.unlock() }
        return problem
    }

    func start() {
        let b = NWBrowser(for: .bonjour(type: NetConfig.serviceType, domain: nil), using: .udp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let games: [DiscoveredGame] = results.compactMap { r in
                guard case let .service(name, _, _, _) = r.endpoint else { return nil }
                return DiscoveredGame(name: name, endpoint: r.endpoint)
            }.sorted { $0.name < $1.name }
            self?.lock.lock()
            self?.found = games
            self?.lock.unlock()
        }
        b.stateUpdateHandler = { [weak self] state in
            print("net: browser \(state)")
            self?.lock.lock()
            switch state {
            case .failed(let e), .waiting(let e): self?.problem = "\(e)"
            case .ready: self?.problem = nil
            default: break
            }
            self?.lock.unlock()
        }
        browser = b
        b.start(queue: queue)
    }

    var games: [DiscoveredGame] {
        lock.lock()
        defer { lock.unlock() }
        return found
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

/// This Mac's addresses on its own network, shown on the host's lobby so a friend can type one in if discovery is blocked.
func localIPv4Addresses() -> [String] {
    var out: [String] = []
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0 else { return out }
    defer { freeifaddrs(head) }
    var cur = head
    while let p = cur {
        let flags = Int32(p.pointee.ifa_flags)
        if let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
           flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: host))
            }
        }
        cur = p.pointee.ifa_next
    }
    // Ordinary home and office ranges first: 100.64-127.x is usually a VPN such as Tailscale.
    func rank(_ a: String) -> Int {
        if a.hasPrefix("192.168.") || a.hasPrefix("10.") { return 0 }
        let parts = a.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4, parts[0] == 172, (16...31).contains(parts[1]) { return 0 }
        if a.hasPrefix("169.254.") { return 3 }
        if parts.count == 4, parts[0] == 100, (64...127).contains(parts[1]) { return 2 }
        return 1
    }
    return out.sorted { rank($0) < rank($1) }
}
