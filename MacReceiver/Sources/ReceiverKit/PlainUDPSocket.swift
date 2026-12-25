import Darwin
import Foundation

/// A blocking BSD UDP socket connected to one host and port. Used by tests and
/// the loopback sender to talk to the receiver the way a phone would.
public final class PlainUDPSocket {
    public enum SocketError: Error { case resolve(String), system(String, Int32) }

    private let fd: Int32

    public init(host: String, port: UInt16) throws {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { throw SocketError.resolve(host) }
        fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw SocketError.system("socket", errno) }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else { let e = errno; close(fd); throw SocketError.system("connect", e) }
    }

    deinit { close(fd) }

    public func send(_ bytes: [UInt8]) throws {
        let n = bytes.withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
        guard n == bytes.count else { throw SocketError.system("send", errno) }
    }

    /// Nil on timeout.
    public func receive(timeout: TimeInterval) -> [UInt8]? {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let left = deadline.timeIntervalSinceNow
            if left <= 0 { return nil }
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&p, 1, Int32((left * 1000).rounded(.up)))
            if r < 0 && errno == EINTR { continue }
            guard r > 0 else { return nil }
            var buf = [UInt8](repeating: 0, count: 2048)
            let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            // ECONNREFUSED from an ICMP port-unreachable is not a datagram; keep waiting.
            if n < 0 { continue }
            return Array(buf.prefix(n))
        }
    }
}
