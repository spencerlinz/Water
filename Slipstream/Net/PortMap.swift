import Foundation
import dnssd

/// Asks the router to pass the game's UDP port on to this Mac while it hosts (NAT-PMP, PCP or UPnP, through the
/// system's own mDNSResponder), so a friend elsewhere can join without anyone setting up port forwarding by hand. It
/// also learns the address the internet sees. The mapping lasts while it is held, and goes when it is stopped or the
/// app quits. Routers that don't do any of these leave it empty: the lobby then says how to forward the port.
final class PortMapper {
    /// The router's public address and the port it passes on, once it has said.
    private(set) var external: (address: String, port: UInt16)?
    /// The router answered no, or there is no router that does this.
    private(set) var failed = false
    /// Tells the lobby when either changes.
    var onChange: (() -> Void)?

    private var ref: DNSServiceRef?

    /// Starts asking for `port` (UDP), for as long as this is held.
    func start(port: UInt16) {
        stop()
        failed = false
        external = nil
        var r: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let err = DNSServiceNATPortMappingCreate(&r, 0, 0, DNSServiceProtocol(kDNSServiceProtocol_UDP), port.bigEndian, port.bigEndian, 7200,
                                                 { _, _, _, error, address, _, _, externalPort, _, context in
            guard let context else { return }
            let me = Unmanaged<PortMapper>.fromOpaque(context).takeUnretainedValue()
            me.answered(error: error, address: address, port: UInt16(bigEndian: externalPort))
        }, context)
        guard err == kDNSServiceErr_NoError, let r else {
            failed = true
            return
        }
        ref = r
        DNSServiceSetDispatchQueue(r, .main)
    }

    func stop() {
        if let ref { DNSServiceRefDeallocate(ref) }
        ref = nil
    }

    deinit { stop() }

    private func answered(error: DNSServiceErrorType, address: UInt32, port: UInt16) {
        // The address comes in network order: its bytes in memory are the four numbers in order.
        let bytes = withUnsafeBytes(of: address) { Array($0) }
        let text = bytes.map(String.init).joined(separator: ".")
        if error == kDNSServiceErr_NoError, address != 0, port != 0, PortMapper.isPublic(bytes) {
            external = (text, port)
            failed = false
        } else {
            // No answer, or a router that is itself behind another (its "public" address is a private one): nobody
            // outside can reach that.
            external = nil
            failed = true
        }
        onChange?()
    }

    /// Whether an IPv4 address can be reached from the internet: not a private, shared (carrier) or local range.
    static func isPublic(_ b: [UInt8]) -> Bool {
        guard b.count == 4 else { return false }
        switch (b[0], b[1]) {
        case (10, _), (127, _), (0, _): return false
        case (172, 16...31), (192, 168), (169, 254): return false
        case (100, 64...127): return false
        default: return b[0] < 224
        }
    }
}
