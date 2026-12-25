import Foundation

/// Little-endian writer and reader for the wire format.
struct ByteWriter {
    private(set) var bytes: [UInt8] = []

    mutating func u8(_ v: UInt8) { bytes.append(v) }
    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { bytes.append(contentsOf: $0) } }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { bytes.append(contentsOf: $0) } }
    mutating func u64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { bytes.append(contentsOf: $0) } }
    mutating func i16(_ v: Int16) { u16(UInt16(bitPattern: v)) }
    mutating func raw<C: Sequence>(_ c: C) where C.Element == UInt8 { bytes.append(contentsOf: c) }
}

struct ByteReader {
    private let bytes: [UInt8]
    private(set) var offset = 0

    init<C: Collection>(_ c: C) where C.Element == UInt8 { bytes = Array(c) }

    var remaining: Int { bytes.count - offset }

    mutating func u8() throws -> UInt8 {
        guard remaining >= 1 else { throw WireError.truncated }
        defer { offset += 1 }
        return bytes[offset]
    }
    mutating func u16() throws -> UInt16 { try fixed(2) }
    mutating func u32() throws -> UInt32 { try fixed(4) }
    mutating func u64() throws -> UInt64 { try fixed(8) }
    mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }

    mutating func raw(_ n: Int) throws -> [UInt8] {
        guard n >= 0, remaining >= n else { throw WireError.truncated }
        defer { offset += n }
        return Array(bytes[offset..<offset + n])
    }

    mutating func rest() -> [UInt8] {
        defer { offset = bytes.count }
        return Array(bytes[offset...])
    }

    private mutating func fixed<T: FixedWidthInteger>(_ n: Int) throws -> T {
        let b = try raw(n)
        var v: T = 0
        for (i, byte) in b.enumerated() { v |= T(byte) << (8 * i) }
        return v
    }
}

public enum WireError: Error, Equatable {
    case truncated
    case unknownType(UInt8)
    case tooManySamples
    case trailingBytes
}
