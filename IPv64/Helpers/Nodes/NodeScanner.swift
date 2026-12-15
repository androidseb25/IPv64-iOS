import Foundation
import Darwin
import IPv64

/// A Node64 found in the local network by `NodeScanner` (answered `/health` without a key).
nonisolated struct FoundNode: Identifiable, Hashable, Sendable {
    /// Normalised API base, e.g. `http://192.168.1.10:8080/api` (what `NodeLocalSheet` stores).
    let apiURL: String
    /// The node's web interface, e.g. `http://192.168.1.10:8080`.
    let webURL: URL
    let version: String?
    var id: String { apiURL }
}

/// Finds Node64 instances in the device's local IPv4 network.
nonisolated enum NodeScanner {
    /// Per probe; the request timeout overrides NodeTransport's 5 s idle timeout (measured: ends after 1.5 s).
    static let probeTimeout: TimeInterval = 1.5
    /// 254 hosts / 48 ≈ 6 waves × 1.5 s ≈ 8 s worst case.
    static let maxInFlight = 48

    /// Scans the local network; returns the found nodes sorted by address. Empty without a local IPv4 network.
    @concurrent
    static func scan() async -> [FoundNode] {
        guard let local = localIPv4() else { return [] }
        let hosts = hosts(address: local.address, netmask: local.netmask)
        return await withTaskGroup(of: (Int, FoundNode)?.self) { group in
            var found: [(Int, FoundNode)] = []
            for (index, host) in hosts.enumerated() {
                if index >= maxInFlight, let result = await group.next() ?? nil { found.append(result) }
                if Task.isCancelled { break }
                group.addTask { await probe(host).map { (index, $0) } }
            }
            for await result in group { if let result { found.append(result) } }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Host addresses of the device's network, ascending, without network, broadcast and the device itself.
    static func hosts(address: UInt32, netmask: UInt32) -> [String] {
        // shortcut: networks wider than /24 are scanned only in the device's /24 (254 probes, ~8 s), upgrade to a staged scan if nodes on other /24s must be found.
        let mask = netmask | 0xFFFF_FF00
        let network = address & mask
        let broadcast = network | ~mask
        guard broadcast &- network >= 2 else { return [] }
        return (network + 1..<broadcast).filter { $0 != address }.map { host in
            [24, 16, 8, 0].map { String(UInt8(truncatingIfNeeded: host >> $0)) }.joined(separator: ".")
        }
    }

    private static func probe(_ host: String) async -> FoundNode? {
        guard let apiURL = LocalNodeURL.normalizeLocalNodeUrl("http://\(host):8080/api"),
              let webURL = URL(string: "http://\(host):8080"),
              // health() uses authorization `.none`, so no key header is sent.
              let client = NodeClientFactory.client(url: apiURL, key: "", timeout: probeTimeout),
              let health = try? await client.node.health(),
              // An empty JSON object from some other server on :8080 is not a node.
              health.status != nil || health.version != nil else { return nil }
        return FoundNode(apiURL: apiURL, webURL: webURL, version: health.version?.nonBlank)
    }

    /// IPv4 address and netmask (host byte order) of Wi-Fi (`en0`) or another Ethernet/hotspot interface
    /// with a private address. VPN (`utun`, `ipsec`), cellular (`pdp_ip`), loopback and AWDL are skipped by name.
    private static func localIPv4() -> (address: UInt32, netmask: UInt32)? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return nil }
        defer { freeifaddrs(head) }
        var fallback: (address: UInt32, netmask: UInt32)?
        for interface in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let entry = interface.pointee
            let name = String(cString: entry.ifa_name)
            let flags = Int32(bitPattern: entry.ifa_flags)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  flags & (IFF_UP | IFF_RUNNING) == (IFF_UP | IFF_RUNNING), flags & IFF_LOOPBACK == 0,
                  let addr = entry.ifa_addr, let mask = entry.ifa_netmask,
                  Int32(addr.pointee.sa_family) == AF_INET else { continue }
            let ipv4 = { (sa: UnsafeMutablePointer<sockaddr>) in
                UInt32(bigEndian: sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr })
            }
            let address = ipv4(addr)
            let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: address >> $0) }
            // isLocalAddress also accepts loopback and link-local; only the private ranges count here.
            guard LocalNodeURL.isLocalAddress(.v4(bytes)), bytes[0] != 127, !(bytes[0] == 169 && bytes[1] == 254) else { continue }
            if name == "en0" { return (address, ipv4(mask)) }
            fallback = fallback ?? (address, ipv4(mask))
        }
        return fallback
    }
}
