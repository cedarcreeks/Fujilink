import Foundation

/// Little-endian reading and writing, and the containers that go over the camera's command socket.
///
/// The camera speaks PTP (ISO 15740) with Fujifilm's own greeting: after an 82-byte introduction, every message is a PTP
/// container as over USB (length, kind, code, transaction, content) sent over TCP.
public enum Wire {
    public static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    public static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
    public static func bytes(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    public static func bytes(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24)]
    }

    /// The pieces one after another. A long sum of them (`a + b + c + …`) says the same and older compilers give up on it.
    public static func join(_ parts: [UInt8]...) -> [UInt8] {
        var all: [UInt8] = []
        for part in parts { all += part }
        return all
    }

    public enum Kind: UInt16 { case command = 1, data = 2, response = 3 }
    public static let headerLength = 12

    public static func container(_ kind: Kind, code: UInt16, transaction: UInt32, content: [UInt8] = []) -> [UInt8] {
        join(bytes(UInt32(headerLength + content.count)), bytes(kind.rawValue), bytes(code), bytes(transaction), content)
    }

    /// PTP string: a count of UTF-16 units (the closing zero included), then the units. Empty is a single 0.
    public static func string(_ s: String) -> [UInt8] {
        if s.isEmpty { return [0] }
        let units = Array(s.utf16.prefix(254)) + [0]
        return [UInt8(units.count)] + units.flatMap { bytes($0) }
    }

    /// Reads a PTP string at `i` and moves past it; nil if it does not fit.
    public static func readString(_ b: [UInt8], _ i: inout Int) -> String? {
        guard i < b.count else { return nil }
        let n = Int(b[i])
        guard i + 1 + 2 * n <= b.count else { return nil }
        let units = (0..<n).map { u16(b, i + 1 + 2 * $0) }
        i += 1 + 2 * n
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }

    // MARK: The greeting

    static let protocolMarker: UInt32 = 0x8F53_E4F2
    /// The same in every program that talks to these cameras; it does not identify anyone.
    static let clientMarker: [UInt8] = [0xAD, 0xA5, 0x48, 0x5D, 0x87, 0xB2, 0x7F, 0x0B, 0xD3, 0xD5, 0xDE, 0xD0, 0, 0, 0, 0]
    static let greetingLength = 82
    static let farewell: [UInt8] = [8, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF]

    /// The introduction: who we are. The camera shows `name` when it asks its owner whether to accept.
    static func greeting(name: String) -> [UInt8] {
        var b = bytes(UInt32(greetingLength)) + bytes(UInt32(1)) + bytes(protocolMarker) + clientMarker
        b += name.utf16.prefix(26).flatMap { bytes($0) }
        return b + [UInt8](repeating: 0, count: greetingLength - b.count)
    }

    static func hex(_ b: [UInt8], limit: Int = 64) -> String {
        b.prefix(limit).map { String(format: "%02X", $0) }.joined(separator: " ") + (b.count > limit ? " … (\(b.count))" : "")
    }
}
