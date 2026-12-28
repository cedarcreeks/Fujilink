import Foundation

/// Everything Fujilink can say to a camera. There is no way to send a number that is not here: `Link` takes an `Order`,
/// and before anything reaches the socket `Firewall` reads the bytes again with a list of its own.
///
/// They only read, except `set`, which moves switches of the session that end with it: which gallery is open, whether
/// sizes are the real ones, whether photos come whole. Nothing here can delete, rename, protect, format or write a file,
/// take a photo, change a setting or a recipe, set the clock or touch the firmware.
public enum Order: Equatable, Sendable {
    case openSession
    case closeSession
    case read(Property)
    case set(Switch)
    case handles
    case info(UInt32)
    case thumbnail(UInt32)
    case part(UInt32, offset: UInt32, length: UInt32)
    /// What opens the gallery of recent cameras: its first photo (details, then miniature), its filters and its dates.
    case galleryFirstInfo, galleryFirstThumbnail, galleryFilters, galleryDates

    /// What can be read.
    public enum Property: UInt16, CaseIterable, Sendable {
        case events = 0xD212, objectCount = 0xD222, galleryState = 0xD22B
        case filteredCount = 0xD620, filteredHandles = 0xD621
        case imageVersion = 0xDF21, objectVersion = 0xDF22, remoteVersion = 0xDF24, remoteObjectVersion = 0xDF25
        case galleryVersion = 0xDF28, autoSaveVersion = 0xDF23
    }

    /// The switches of the session.
    public enum Switch: Equatable, Sendable {
        /// Which gallery: 20 for cameras that know Fujifilm's current phone app, 11 and 2 for the earlier ones.
        case gallery(Gallery)
        /// The same switch, for a camera that is in PC AUTO SAVE.
        case autoSave(AutoSave)
        /// What earlier cameras expect before their gallery: the state they already said they are in.
        case remoteAccess
        /// Repeats to the camera the version it has just given (the camera waits for it); any other value is refused.
        case agree(Version, [UInt8])
        case wholePhotos(Bool)
        case realSizes(Bool)
    }
    public enum Gallery: UInt16, CaseIterable, Sendable { case current = 20, remote = 11, all = 2 }
    public enum Version: UInt16, CaseIterable, Sendable { case object = 0xDF22, remoteObject = 0xDF25, gallery = 0xDF28, autoSave = 0xDF23 }
    public enum AutoSave: UInt16, CaseIterable, Sendable { case itsState = 3, remote = 5 }

    /// The largest piece of a photo asked for at once.
    public static let window: UInt32 = 1 << 20
    static let firstOfGallery: UInt32 = 0x1000_0001

    var code: UInt16 {
        switch self {
        case .openSession: return 0x1002
        case .closeSession: return 0x1003
        case .handles: return 0x1007
        case .info: return 0x1008
        case .thumbnail: return 0x100A
        case .read: return 0x1015
        case .set: return 0x1016
        case .part: return 0x101B
        case .galleryFilters: return 0x9050
        case .galleryDates: return 0x9053
        case .galleryFirstInfo: return 0x9054
        case .galleryFirstThumbnail: return 0x9055
        }
    }

    var parameters: [UInt32] {
        switch self {
        case .openSession: return [1]
        case .closeSession, .galleryFilters: return []
        case .handles: return [0xFFFF_FFFF, 0, 0]
        case let .info(h), let .thumbnail(h): return [h]
        case let .part(h, offset, length): return [h, offset, length]
        case let .read(p): return [UInt32(p.rawValue)]
        case let .set(s): return [UInt32(s.property)]
        case .galleryDates: return [0, 30000]
        case .galleryFirstInfo, .galleryFirstThumbnail: return [Self.firstOfGallery]
        }
    }

    func packet(transaction: UInt32) -> [UInt8] {
        let command = Wire.container(.command, code: code, transaction: transaction, content: parameters.flatMap { Wire.bytes($0) })
        guard case let .set(s) = self else { return command }
        return command + Wire.container(.data, code: code, transaction: transaction, content: s.value)
    }

    /// For the session's log.
    var label: String {
        switch self {
        case let .read(p): return String(format: "read %@ %04X", "\(p)", p.rawValue)
        case let .set(s): return String(format: "set %@ %04X=", "\(s)", s.property) + Wire.hex(s.value)
        default: return "\(self)"
        }
    }
}

extension Order.Switch {
    var property: UInt16 {
        switch self {
        case .gallery, .autoSave: return 0xDF01
        case .remoteAccess: return 0xDF00
        case let .agree(v, _): return v.rawValue
        case .wholePhotos: return 0xD226
        case .realSizes: return 0xD227
        }
    }
    var value: [UInt8] {
        switch self {
        case let .gallery(g): return Wire.bytes(g.rawValue)
        case let .autoSave(m): return Wire.bytes(m.rawValue)
        case .remoteAccess: return Wire.bytes(UInt16(6))
        case let .agree(_, v): return v
        case let .wholePhotos(on): return Wire.bytes(UInt16(on ? 2 : 0))
        case let .realSizes(on): return Wire.bytes(UInt16(on ? 1 : 0))
        }
    }
}

/// The last thing before the socket: reads the bytes about to go out and says why not, or nil if they may go. Its list is
/// written apart from `Order` on purpose, in numbers: a mistake in one of the two does not reach the camera.
public struct Firewall {
    /// What the camera has said its versions are: the only values that can be sent back.
    private var versions: [UInt16: [UInt8]] = [:]
    /// The camera has said, in its news, that it is in PC AUTO SAVE. Only then may it hear what belongs there.
    private var autoSave = false

    public init() {}

    public mutating func heard(_ property: UInt16, _ value: [UInt8]) {
        versions[property] = value
        guard property == 0xD212, value.count >= 2 else { return }
        for k in stride(from: 2, to: value.count - 5, by: 6) where Wire.u16(value, k) == 0xDF00 { autoSave = Wire.u32(value, k + 2) == 3 }
    }

    private static let readable: Set<UInt32> = [0xD212, 0xD222, 0xD22B, 0xD620, 0xD621, 0xDF21, 0xDF22, 0xDF23, 0xDF24, 0xDF25, 0xDF28]
    private static let switches: [UInt32: Set<UInt16>] = [0xDF00: [6], 0xDF01: [2, 11, 20], 0xD226: [0, 2], 0xD227: [0, 1]]

    public func refusal(_ b: [UInt8]) -> String? {
        if b == [8, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF] { return nil }
        if b.count == 82, Wire.u32(b, 0) == 82, Wire.u32(b, 4) == 1, Wire.u32(b, 8) == 0x8F53_E4F2 { return nil }
        guard b.count >= 12, Wire.u16(b, 4) == 1 else { return "not an order" }
        let length = Int(Wire.u32(b, 0)), code = Wire.u16(b, 6), tid = Wire.u32(b, 8)
        guard length >= 12, length <= 24, length % 4 == 0, length <= b.count else { return "an order of \(length) bytes" }
        let p = stride(from: 12, to: length, by: 4).map { Wire.u32(b, $0) }
        let rest = Array(b[length...])
        let what = String(format: "order %04X ", code) + p.map { String(format: "%X", $0) }.joined(separator: ",")
        if code == 0x1016 {
            guard p.count == 1, rest.count >= 12, Wire.u32(rest, 0) == UInt32(rest.count), Wire.u16(rest, 4) == 2,
                  Wire.u16(rest, 6) == code, Wire.u32(rest, 8) == tid else { return "\(what): without its value" }
            let v = Array(rest[12...])
            if autoSave, p[0] == 0xDF01 { return [[3, 0], [5, 0]].contains(v) ? nil : "\(what) = \(Wire.hex(v)), in PC AUTO SAVE" }
            if let allowed = Self.switches[p[0]] {
                return v.count == 2 && allowed.contains(Wire.u16(v, 0)) ? nil : "\(what) = \(Wire.hex(v))"
            }
            guard [0xDF22, 0xDF25, 0xDF28].contains(p[0]) || autoSave && p[0] == 0xDF23 else { return "\(what): that cannot be set" }
            return !v.isEmpty && v.count <= 4 && versions[UInt16(p[0])] == v ? nil : "\(what) = \(Wire.hex(v)): not what the camera said"
        }
        guard rest.isEmpty else { return "\(what): with content" }
        let ok: Bool
        switch code {
        case 0x1002: ok = p == [1]
        case 0x1003, 0x9050: ok = p.isEmpty
        case 0x1007: ok = p == [0xFFFF_FFFF, 0, 0]
        case 0x1008, 0x100A: ok = p.count == 1
        case 0x1015: ok = p.count == 1 && Self.readable.contains(p[0])
        case 0x101B: ok = p.count == 3 && p[2] > 0 && p[2] <= 0x10_0000
        case 0x9053: ok = p == [0, 30000]
        case 0x9054, 0x9055: ok = p == [0x1000_0001]
        default: ok = false
        }
        return ok ? nil : what
    }
}
