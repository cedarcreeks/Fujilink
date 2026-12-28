import Darwin
import Foundation

public enum LinkError: Error, Equatable, CustomStringConvertible, Sendable {
    case cannotConnect(String)
    case notACamera
    case refusedUs(UInt32)
    case timedOut(String)
    case closed
    /// The camera answered something that is not an answer to what was asked; the connection is not used again.
    case garbled(String)
    /// The camera understood and said no.
    case answered(UInt16, String)
    /// Fujilink's own firewall: it never left the Mac.
    case forbidden(String)
    case cancelled
    /// The card, or the camera on its cable, is no longer connected to the Mac.
    case unplugged
    /// Another program is waiting for cameras at this port: Fujifilm's own, most likely.
    case occupied(UInt16)
    /// macOS could not read the card, and says why.
    case unreadable(String)

    public var description: String {
        switch self {
        case let .cannotConnect(s): return "no connection with the camera (\(s))"
        case .notACamera: return "what answered is not a Fujifilm camera"
        case let .refusedUs(r): return String(format: "the camera did not accept the connection (%X)", r)
        case let .timedOut(s): return "the camera did not answer in time (\(s))"
        case .closed: return "the camera closed the connection"
        case let .garbled(s): return "the camera's answer makes no sense (\(s))"
        case let .answered(c, s): return String(format: "the camera said no: %04X (%@)", c, s)
        case let .forbidden(s): return "Fujilink refused to send this: \(s)"
        case .cancelled: return "cancelled"
        case .unplugged: return "it is no longer connected to the Mac"
        case let .occupied(p): return "another program is already waiting for cameras (port \(p))"
        case let .unreadable(s): return "macOS could not read the card (\(s))"
        }
    }
    /// The connection cannot be used after this.
    public var endsTheConnection: Bool {
        switch self {
        case .answered, .forbidden: return false
        default: return true
        }
    }
    /// The camera went away (to sleep, or out of reach), and knocking again later makes sense. Not after an answer that makes no
    /// sense, nor when nobody pressed OK on it.
    public var mayPass: Bool {
        switch self {
        case .closed, .cannotConnect, .unplugged: return true
        case let .timedOut(s): return s != "OK on the camera"
        default: return false
        }
    }
}

/// The command socket. One order at a time; blocks the thread that calls it. The only `write` of the program is here, and
/// everything goes through the firewall first.
final class Link {
    struct Answer { var code: UInt16; var content: [UInt8] }

    private var fd: Int32 = -1
    private var firewall = Firewall()
    private var transaction: UInt32 = 0
    private let log: SessionLog
    private let stop: Stop
    private(set) var usable = false
    /// Of the answer being received: when the last bytes came and the longest silence between two reads.
    private var lastRead: Date?, longestSilence: TimeInterval = 0
    /// No answer is longer than a piece of a photo with its header; more is a camera that has lost the thread.
    static let longestAnswer = Int(Order.window) + 4096

    init(log: SessionLog, stop: Stop) { (self.log, self.stop) = (log, stop) }
    deinit { if fd >= 0 { Darwin.close(fd) } }

    // MARK: Socket

    func connect(host: String, port: UInt16, timeout: TimeInterval) throws {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &a.sin_addr) == 1 else { throw LinkError.cannotConnect("\(host) is not an address") }
        if fd >= 0 { Darwin.close(fd) }
        fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.cannotConnect(String(cString: strerror(errno))) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
        // The camera's network has no way out: with a cable or a VPN also up, macOS could send this elsewhere.
        if var index = Network.interface(near: host).map({ if_nametoindex($0) }), index != 0 {
            setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size))
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if r != 0 {
            guard errno == EINPROGRESS else { throw LinkError.cannotConnect(String(cString: strerror(errno))) }
            do { try wait(POLLOUT, until: Date() + timeout, "connecting") } catch LinkError.timedOut {
                throw LinkError.cannotConnect("nothing answers at \(host)")
            }
            var e: Int32 = 0, n = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &n)
            guard e == 0 else { throw LinkError.cannotConnect(String(cString: strerror(e))) }
        }
        usable = true
    }

    /// Stopping lets the answer on its way arrive, for a moment: then the camera can be told goodbye instead of being left
    /// halfway.
    private func wait(_ what: Int32, until: Date, _ doing: String) throws {
        while true {
            if let s = stop.since, !usable || -s.timeIntervalSinceNow > 3 { throw LinkError.cancelled }
            let left = until.timeIntervalSinceNow
            if left <= 0 { throw LinkError.timedOut(doing) }
            var p = pollfd(fd: fd, events: Int16(what), revents: 0)
            // in short waits, so that cancelling is felt at once
            let r = poll(&p, 1, Int32(min(left, 0.1) * 1000) + 1)
            if r > 0 { return }
            if r < 0 && errno != EINTR { throw LinkError.closed }
        }
    }

    /// Not private so that the checks can ask it for what no `Order` can say, and see that it does not leave.
    func send(_ b: [UInt8], _ doing: String) throws {
        if let why = firewall.refusal(b) {
            log.write("REFUSED \(why)")
            throw LinkError.forbidden(why)
        }
        var sent = 0
        let until = Date() + 10
        while sent < b.count {
            try wait(POLLOUT, until: until, doing)
            let n = b.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + sent, b.count - sent) }
            if n < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            guard n > 0 else { throw LinkError.closed }
            sent += n
        }
    }

    private func receive(_ count: Int, until: Date, _ doing: String) throws -> [UInt8] {
        var b = [UInt8](repeating: 0, count: count), got = 0
        while got < count {
            try wait(POLLIN, until: until, doing)
            let n = b.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + got, count - got) }
            if n < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            guard n > 0 else { throw LinkError.closed }
            got += n
            let now = Date()
            if let l = lastRead { longestSilence = max(longestSilence, now.timeIntervalSince(l)) }
            lastRead = now
        }
        return b
    }

    // MARK: Orders

    /// Introduces us; returns the camera's name. A camera that is still busy is asked again, a few times.
    func greet(name: String, timeout: TimeInterval, pause seconds: TimeInterval) throws -> String {
        try guarding {
            for attempt in 1...6 {
                try send(Wire.greeting(name: name), "the greeting")
                let until = Date() + timeout
                let head = try receive(8, until: until, "the greeting")
                let length = Int(Wire.u32(head, 0)), kind = Wire.u32(head, 4)
                guard length >= 12, length <= 512 else { throw LinkError.notACamera }
                let rest = try receive(length - 8, until: until, "the greeting")
                // what it says of itself includes a number of its own, which identifies the camera: not written
                log.write("greeting \(attempt): kind \(kind), \(rest.count) bytes\(kind == 5 && rest.count >= 4 ? ", " + Wire.hex(rest, limit: 4) : "")")
                if kind == 2, rest.count >= 20 {
                    let units = stride(from: 20, to: rest.count - 1, by: 2).map { Wire.u16(rest, $0) }
                    return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
                }
                guard kind == 5, rest.count >= 4 else { throw LinkError.notACamera }
                let reason = Wire.u32(rest, 0)
                guard reason == 0x2019, attempt < 6 else { throw LinkError.refusedUs(reason) }
                try pause(seconds)
            }
            throw LinkError.refusedUs(0x2019)
        }
    }

    /// Sends an order and waits for all of its answer. A camera that says «busy» is asked again.
    @discardableResult
    func send(_ order: Order, timeout: TimeInterval = 10) throws -> [UInt8] {
        for attempt in 1... {
            let a = try once(order, timeout: timeout)
            if a.code == 0x2001 {
                if case let .read(p) = order { firewall.heard(p.rawValue, a.content) }
                return a.content
            }
            guard a.code == 0x2019, attempt < 6 else { throw LinkError.answered(a.code, order.label) }
            try pause(0.1)
        }
        fatalError("unreachable")
    }

    private func once(_ order: Order, timeout: TimeInterval) throws -> Answer {
        guard usable else { throw LinkError.closed }
        return try guarding {
            transaction += 1
            let tid = transaction, t0 = Date(), doing = order.label
            try send(order.packet(transaction: tid), doing)
            let until = Date() + timeout
            var content: [UInt8]?, first: TimeInterval?
            (lastRead, longestSilence) = (nil, 0)
            while true {
                let h = try receive(Wire.headerLength, until: until, doing)
                first = first ?? -t0.timeIntervalSinceNow
                let length = Int(Wire.u32(h, 0)), kind = Wire.u16(h, 4), code = Wire.u16(h, 6)
                guard length >= Wire.headerLength, length <= Self.longestAnswer else { throw LinkError.garbled("\(doing): \(length) bytes") }
                guard Wire.u32(h, 8) == tid else { throw LinkError.garbled("\(doing): the answer to another order") }
                let body = try receive(length - Wire.headerLength, until: until, doing)
                switch Wire.Kind(rawValue: kind) {
                case .data where content == nil && code == order.code: content = body
                case .response:
                    let c = content ?? []
                    log.write(String(format: "%@ → %04X, %d bytes, %.0f ms", doing, code, c.count, -t0.timeIntervalSinceNow * 1000)
                        + (order.showsContent && !c.isEmpty ? ": \(Wire.hex(c))" : "")
                        + (order.code == 0x101B ? String(format: "; first %.0f ms, silence %.0f ms", (first ?? 0) * 1000, longestSilence * 1000) : ""))
                    return Answer(code: code, content: c)
                default: throw LinkError.garbled("\(doing): kind \(kind), code \(String(code, radix: 16))")
                }
            }
        }
    }

    /// After any failure of the conversation the socket is not used again: what comes next could be an old answer.
    private func guarding<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch let e as LinkError {
            if e.endsTheConnection {
                usable = false
                log.write("connection lost: \(e)")
            }
            throw e
        }
    }

    func pause(_ seconds: TimeInterval) throws {
        let until = Date() + seconds
        while until.timeIntervalSinceNow > 0 {
            if stop.isSet { throw LinkError.cancelled }
            usleep(UInt32(min(0.05, max(0.001, until.timeIntervalSinceNow)) * 1_000_000))
        }
    }

    /// Says goodbye, if there is still someone listening, and closes.
    func close() {
        if fd < 0 { return }
        if usable { try? send(Wire.farewell, "goodbye") }
        usable = false
        Darwin.close(fd)
        fd = -1
        log.write("closed")
    }
}

private extension Order {
    var showsContent: Bool {
        switch self {
        case .part, .thumbnail, .galleryFirstThumbnail: return false
        default: return true
        }
    }
}

/// A flag that another thread raises to stop what is under way.
public final class Stop: @unchecked Sendable {
    private let lock = NSLock()
    private var raised: Date?
    public init() {}
    public var since: Date? { lock.withLock { raised } }
    public var isSet: Bool { since != nil }
    public func raise() { lock.withLock { raised = raised ?? Date() } }
    public func lower() { lock.withLock { raised = nil } }
}

/// What was said to the camera and what it answered, one line per order, without photos. It stays on this Mac: with the
/// Mac on the camera's network there is no internet, and this is what is left to read afterwards. Whoever asks for help may
/// paste it in public: neither the camera's own number nor the person's folders are written in it.
public final class SessionLog: @unchecked Sendable {
    public let url: URL?
    private let handle: FileHandle?
    private let lock = NSLock()
    private let start = Date()
    private var kept: [String] = []

    /// `folder` nil keeps it only in memory.
    public init(folder: URL?) {
        guard let folder else { (url, handle) = (nil, nil); return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let u = folder.appendingPathComponent("session-\(f.string(from: Date()))-\(getpid()).log")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: u.path, contents: nil)
        (url, handle) = (u, try? FileHandle(forWritingTo: u))
    }

    /// The person's folder. Inside macOS's sandbox, where the app runs, Foundation answers with the app's own.
    public static let home: String = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
    public static var defaultFolder: URL { URL(fileURLWithPath: home).appendingPathComponent("Library/Logs/Fujilink") }

    /// «X-T30 II-1A2B» → «X-T30 II-…»: the end comes from the serial number.
    static func withoutSerial(_ s: String) -> String { s.replacingOccurrences(of: "-[0-9A-Fa-f]{4,}$", with: "-…", options: .regularExpression) }

    public func write(_ s: String) {
        let line = String(format: "%8.3f  ", -start.timeIntervalSinceNow) + s.replacingOccurrences(of: Self.home, with: "~")
        lock.withLock {
            kept.append(line)
            if kept.count > 5000 { kept.removeFirst(1000) }
            handle?.write(Data((line + "\n").utf8))
        }
    }
    public var lines: [String] { lock.withLock { kept } }
}

/// The Mac's own addresses: how to know that it is on the camera's network without asking for the network's name, which
/// macOS only gives to programs allowed to know where the Mac is.
public enum Network {
    public static let cameraAddress = "192.168.0.1"
    public static let commandPort: UInt16 = 55740

    static func addresses() -> [(interface: String, address: String, mask: String)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [(String, String, String)] = []
        func text(_ a: UnsafeMutablePointer<sockaddr>) -> String? {
            var b = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            return a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { inet_ntop(AF_INET, &$0.pointee.sin_addr, &b, socklen_t(b.count)) }.map { String(cString: $0) }
        }
        var p = list
        while let e = p?.pointee {
            p = e.ifa_next
            guard let a = e.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            guard let address = text(a), let mask = e.ifa_netmask.flatMap(text) else { continue }
            found.append((String(cString: e.ifa_name), address, mask))
        }
        return found
    }

    /// Whether `host` is on the network of this address, by its mask. An X-T30 II, which is 192.168.0.1, gives the Mac a different
    /// address each time (192.168.16.2, 192.168.84.2…) with the mask 255.255.0.0: the first three numbers say nothing.
    static func reaches(_ host: String, from address: String, mask: String) -> Bool {
        func number(_ s: String) -> UInt32 { UInt32(bigEndian: inet_addr(s)) }
        let m = number(mask)
        return m != 0 && number(host) & m == number(address) & m
    }

    /// The interface whose network has `host` in it; nil if there is none.
    static func interface(near host: String) -> String? {
        addresses().first { $0.interface.hasPrefix("en") && reaches(host, from: $0.address, mask: $0.mask) }?.interface
    }

    /// Whether it is on one of the Mac's own networks: a Wi-Fi or a cable, or a network that the Mac shares.
    static func isNear(_ host: String) -> Bool {
        addresses().contains { a in ["en", "bridge", "ap", "lo"].contains { a.interface.hasPrefix($0) } && reaches(host, from: a.address, mask: a.mask) }
    }

    /// Whether the Mac may be on a camera's network. Some home networks use the same numbers: only the greeting tells.
    public static var mayBeOnCamera: Bool { interface(near: cameraAddress) != nil }
}
