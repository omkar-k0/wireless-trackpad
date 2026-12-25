/// Sliding 64-packet replay window over the datagram counter.
/// Check first, then commit only after the tag verified, so a forged packet
/// with a huge counter cannot slide the window and lock out real traffic.
public struct ReplayWindow: Sendable {
    public static let size: UInt64 = 64
    public private(set) var highest: UInt64 = 0
    private var bitmap: UInt64 = 0

    public init() {}

    /// Counter 0 is never valid; senders start at 1.
    public func accepts(_ counter: UInt64) -> Bool {
        if counter == 0 { return false }
        if counter > highest { return true }
        let back = highest - counter
        if back >= ReplayWindow.size { return false }
        return bitmap & (1 << back) == 0
    }

    public mutating func commit(_ counter: UInt64) {
        if counter > highest {
            let shift = counter - highest
            bitmap = shift >= ReplayWindow.size ? 0 : bitmap << shift
            bitmap |= 1
            highest = counter
        } else {
            bitmap |= 1 << (highest - counter)
        }
    }
}
