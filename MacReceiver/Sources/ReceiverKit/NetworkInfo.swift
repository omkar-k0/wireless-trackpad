import Darwin
import Foundation
import SystemConfiguration

public enum NetworkInfo {
    /// The name people know this Mac by (System Settings > General > Sharing).
    public static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    /// First usable IPv4 address for the QR code: Wi-Fi/Ethernet (en*) before
    /// other interfaces, routable before link-local, never loopback.
    public static func primaryIPv4() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        var found: [(name: String, ip: String)] = []
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = p.pointee
            let flags = Int32(ifa.ifa_flags)
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: ifa.ifa_name), String(cString: host)))
        }
        func rank(_ e: (name: String, ip: String)) -> Int {
            (e.ip.hasPrefix("169.254.") ? 2 : 0) + (e.name.hasPrefix("en") ? 0 : 1)
        }
        return found.enumerated().min { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }?.element.ip
    }
}
