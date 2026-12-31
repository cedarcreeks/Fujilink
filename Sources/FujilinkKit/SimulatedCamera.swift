import Darwin
import Foundation

/// A camera that is not there: listens on this Mac and answers as published descriptions say that these cameras do, with
/// the faults one asks it for. Everything it hears is kept, and whatever a camera could be harmed by, or simply is not
/// known here, is counted in `violations`.
public final class SimulatedCamera: @unchecked Sendable {
    public struct File: Sendable {
        public var name: String, date: String, data: [UInt8], thumbnail: [UInt8], width: UInt32, height: UInt32, orientation: Int
        public init(name: String, date: String, data: [UInt8], thumbnail: [UInt8] = [], width: UInt32 = 6240, height: UInt32 = 4160, orientation: Int = 1) {
            (self.name, self.date, self.data, self.thumbnail, self.width, self.height) = (name, date, data, thumbnail, width, height)
            self.orientation = orientation
        }
    }
    public struct Behaviour: Sendable {
        /// The state it says it is in: 6 with the remote menus of current cameras, 2 for old ones.
        public var state: UInt32 = 6
        /// In PC AUTO SAVE (state 3): what it takes for the mode.
        public var autoSaveModes: Set<UInt16> = [3]
        /// How many times it says «waiting for OK» first.
        public var waitsForOK = 0
        public var remoteVersion: UInt32? = 0x2_000A
        public var galleryVersion: UInt32? = 1
        public var refusesGalleries: Set<UInt16> = []
        /// The gallery's list begins with the oldest file. An X-T30 II begins with the newest.
        public var listsOldestFirst = false
        /// The current gallery leaves the RAF files out, though it counts them: what an X-T30 II seems to do.
        public var currentHidesRaw = false
        /// It says «access denied» about the RAF files, though it counts them: an X-T30 II (23-12-2026).
        public var refusesRaw = false
        /// «I cannot list the files».
        public var refusesHandles = false
        public var busyGreetings = 0
        /// Says «busy» the first times to each switch.
        public var busySwitches = 0
        /// Ends each piece at a random point.
        public var cutsPieces = false
        /// Never answers this order.
        public var silentTo: UInt16?
        /// Hangs up after so many pieces; only in the first `hangsUpVisits` conversations, or in all of them (nil).
        public var hangsUpAfterPieces: Int?
        public var hangsUpVisits: Int?
        /// After so many questions about its files it says «access denied» to all the others, and only hangs up later: what an
        /// X-T30 II said in the middle of a copy (31-12-2026). Only in the first conversation.
        public var deniesAfter: Int?
        /// It tells of this file in its list, and never gives it whole.
        public var deniesWhole: String?
        /// The file ends here though its length says more.
        public var endsAt: Int?
        /// Answers piece number n with the number of another order.
        public var confusesPiece: Int?
        /// Announces an answer of this length.
        public var absurdLength: UInt32?
        /// Each reading gives different bytes.
        public var unstable = false
        /// Gives more bytes than asked for in this piece.
        public var overflowsPiece: Int?
        /// Puts 1 MiB where the length goes, and the length five bytes later.
        public var misplacesLength = false
        /// Sends a small copy whatever it is asked for (the camera's own setting to reduce photos for phones).
        public var alwaysReduced: [UInt8]?
        public var pause: TimeInterval = 0
        /// How long it thinks before a file's details: with either switch on, and with both off. A real X-T30 II takes 0.6 s
        /// with them on (first test, 23-12-2026).
        public var detailsWhole: TimeInterval = 0, detailsQuick: TimeInterval = 0
        public init() {}
    }

    public let port: UInt16
    public let name: String
    private let listener: Int32
    private let lock = NSLock()
    private var files: [UInt32: File]
    private var how: Behaviour
    private var heardOrders: [(code: UInt16, parameters: [UInt32], value: [UInt8])] = []
    private var bad: [String] = []
    private var goodbyes = 0, cleanEnds = 0
    private var down = false, talking = false
    private var guest: Int32 = -1, received = 0, deafUntil = Date.distantPast
    private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15

    public var orders: [(code: UInt16, parameters: [UInt32], value: [UInt8])] { lock.withLock { heardOrders } }
    public var violations: [String] { lock.withLock { bad } }
    /// How many conversations it has begun.
    public var visits: Int { lock.withLock { received } }
    /// Leaves in the middle of whatever it is doing, as when it goes to sleep; for `seconds` it hangs up on whoever knocks.
    public func leave(for seconds: TimeInterval = 0) {
        lock.withLock {
            deafUntil = Date() + seconds
            if guest >= 0 { shutdown(guest, SHUT_RDWR) }
        }
    }
    /// What is on the card from the next conversation on: more photos, or another card.
    public func change(_ card: [UInt32: File]) { lock.withLock { files = card } }
    /// Sessions that ended with everything as it was and a goodbye.
    public var politeEnds: Int { lock.withLock { min(goodbyes, cleanEnds) } }

    public init?(name: String = "X-T30 II", files: [UInt32: File], behaviour: Behaviour = Behaviour()) {
        (self.name, self.files, how) = (name, files, behaviour)
        signal(SIGPIPE, SIG_IGN)
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let fd = listener
        let ok = withUnsafeMutablePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, n) == 0 && listen(fd, 4) == 0 && getsockname(fd, $0, &n) == 0 }
        }
        port = UInt16(bigEndian: a.sin_port)
        guard ok else { Darwin.close(fd); return nil }
        Thread.detachNewThread { [weak self] in
            // Only this thread closes the socket, once: a number closed twice may already be somebody else's connection.
            defer { Darwin.close(fd) }
            while let self, !self.lock.withLock({ self.down }) {
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                guard poll(&p, 1, 20) > 0 else { continue }
                let c = accept(fd, nil, nil)
                if c < 0 { return }
                if self.lock.withLock({ self.deafUntil > Date() }) { Darwin.close(c); continue }
                self.lock.withLock { (self.talking, self.guest, self.received) = (true, c, self.received + 1) }
                self.serve(c)
                self.lock.withLock { self.guest = -1 }
                Darwin.close(c)
                self.lock.withLock { self.talking = false }
            }
        }
    }
    public func shutDown() { lock.withLock { down = true } }
    /// Waits until the visitor's last words have been read: they arrive in another thread, and what the camera heard is only
    /// complete then. False if it is still talking after `seconds`.
    @discardableResult public func waitForSilence(_ seconds: Double = 5) -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while lock.withLock({ talking }) {
            if Date() > end { return false }
            usleep(500)
        }
        return true
    }

    // MARK: One visitor

    private func random(_ n: Int) -> Int {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Int(seed % UInt64(max(1, n)))
    }
    private func read(_ fd: Int32, _ n: Int) -> [UInt8]? {
        var b = [UInt8](repeating: 0, count: n), got = 0
        while got < n {
            let r = b.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + got, n - got) }
            if r <= 0 { return nil }
            got += r
        }
        return b
    }
    private func write(_ fd: Int32, _ b: [UInt8]) {
        var sent = 0
        while sent < b.count {
            let r = b.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + sent, b.count - sent) }
            if r <= 0 { return }
            sent += r
        }
    }
    private func broken(_ s: String) { lock.withLock { bad.append(s) } }

    static let writes: [UInt16: String] = [
        0x100B: "delete", 0x100C: "send a file", 0x100D: "send a file", 0x100E: "take a photo", 0x100F: "format", 0x1010: "reset",
        0x1012: "protect", 0x1013: "switch off", 0x1017: "reset a setting", 0x1019: "move", 0x101A: "copy", 0x101C: "open the shutter",
        0x900C: "send a file", 0x900D: "send a file", 0x901D: "send a file", 0x9020: "film", 0x9040: "send firmware", 0x9041: "send firmware",
        0x9042: "send firmware", 0x9804: "rename",
    ]

    private func serve(_ fd: Int32) {
        let (files, visit) = lock.withLock { (self.files, received) }
        // the greeting
        var busy = how.busyGreetings
        while true {
            guard let g = read(fd, 82) else { return }
            guard Wire.u32(g, 0) == 82, Wire.u32(g, 4) == 1, Wire.u32(g, 8) == 0x8F53_E4F2 else { return broken("not a greeting: \(Wire.hex(g))") }
            if busy > 0 {
                busy -= 1
                write(fd, Wire.join(Wire.bytes(UInt32(12)), Wire.bytes(UInt32(5)), Wire.bytes(UInt32(0x2019))))
                continue
            }
            var ack = Wire.join(Wire.bytes(UInt32(68)), Wire.bytes(UInt32(2)), Wire.bytes(UInt32(0)), [UInt8](repeating: 0x5A, count: 16))
            ack += name.utf16.prefix(19).flatMap { Wire.bytes($0) }
            write(fd, ack + [UInt8](repeating: 0, count: 68 - ack.count))
            break
        }
        var open = false, gallery: UInt16 = 0, remote = false, whole: UInt16 = 0, real: UInt16 = 0, waits = how.waitsForOK
        var primed: UInt32?, pieces = 0, last: UInt32 = 0, questions = 0
        var busySwitch: [UInt32: Int] = [:]
        while let h = read(fd, 8) {
            if h == Wire.farewell { lock.withLock { goodbyes += 1 }; return }
            let length = Int(Wire.u32(h, 0))
            guard length >= 12, length <= 64, Wire.u16(h, 4) == 1, let rest = read(fd, length - 8) else { return broken("not an order: \(Wire.hex(h))") }
            let code = Wire.u16(h, 6), tid = Wire.u32(rest, 0)
            let p = stride(from: 4, to: rest.count - 3, by: 4).map { Wire.u32(rest, $0) }
            var value: [UInt8] = []
            if code == 0x1016 {
                guard let d = read(fd, 12), Wire.u16(d, 4) == 2, let v = read(fd, Int(Wire.u32(d, 0)) - 12) else { return broken("a switch without value") }
                value = v
            }
            lock.withLock { heardOrders.append((code, p, value)) }
            if tid != last + 1 { broken("order number \(tid) after \(last)") }
            last = tid
            if how.pause > 0 { usleep(UInt32(how.pause * 1_000_000)) }
            if how.silentTo == code { continue }
            func say(_ r: UInt16 = 0x2001, _ content: [UInt8]? = nil, tid t: UInt32? = nil) {
                if let a = how.absurdLength, content != nil { return write(fd, Wire.join(Wire.bytes(a), [2, 0], Wire.bytes(code), Wire.bytes(tid))) }
                write(fd, (content.map { Wire.container(.data, code: code, transaction: t ?? tid, content: $0) } ?? [])
                    + Wire.container(.response, code: r, transaction: t ?? tid))
            }
            if let w = Self.writes[code] { broken("asked to \(w) (\(String(code, radix: 16)))"); say(0x200F); continue }
            if how.state == 3, ![0x1002, 0x1003, 0x1015, 0x1016, 0x1008, 0x101B].contains(code) { broken("\(String(code, radix: 16)) in PC AUTO SAVE"); say(0x2005); continue }
            if [0x1008, 0x100A, 0x101B].contains(code), let n = how.deniesAfter, visit == 1 {
                questions += 1
                if questions > n + 3 { return }
                if questions > n { say(0x200F); continue }
            }
            guard open || code == 0x1002 else { broken("\(String(code, radix: 16)) without a session"); say(0x2003); continue }
            switch code {
            case 0x1002: open = true; say()
            case 0x1003:
                if whole == 0 && real == 0 { lock.withLock { cleanEnds += 1 } }
                open = false; say()
            case 0x1015:
                switch p.first ?? 0 {
                case 0xD212:
                    let state = waits > 0 ? 0 : how.state
                    waits -= 1
                    let e: [(UInt16, UInt32)] = [(0xDF00, state), (0xD220, 1), (0xD222, UInt32(files.count))]
                    say(0x2001, Wire.join(Wire.bytes(UInt16(e.count)), e.flatMap { Wire.join(Wire.bytes($0.0), Wire.bytes($0.1)) }))
                case 0xD222: say(0x2001, Wire.bytes(UInt32(files.count)))
                case 0xD620, 0xD621:
                    let listed = files.filter { !(how.currentHidesRaw || how.refusesRaw) || !$0.value.name.hasSuffix("RAF") }.keys
                    if p[0] == 0xD620 { say(0x2001, Wire.bytes(UInt32(listed.count))); continue }
                    let newest = listed.sorted { (files[$0]!.date, $0) > (files[$1]!.date, $1) }
                    say(0x2001, Wire.bytes(UInt32(newest.count)) + (how.listsOldestFirst ? newest.reversed() : newest).flatMap { Wire.bytes($0) })
                case 0xD22B: say(0x2001, Wire.bytes(UInt32(0)))
                case 0xDF21, 0xDF22, 0xDF25: say(0x2001, Wire.bytes(UInt32(4)))
                case 0xDF23: if how.state == 3 { say(0x2001, Wire.bytes(UInt32(1))) } else { broken("reads DF23"); say(0x200A) }
                case 0xDF24: if let v = how.remoteVersion { say(0x2001, Wire.bytes(v)) } else { say(0x200A) }
                case 0xDF28: if let v = how.galleryVersion { say(0x2001, Wire.bytes(v)) } else { say(0x200A) }
                default: broken("reads \(String(p.first ?? 0, radix: 16))"); say(0x200A)
                }
            case 0x1016:
                let prop = p.first ?? 0
                if busySwitch[prop, default: 0] < how.busySwitches { busySwitch[prop, default: 0] += 1; say(0x2019); continue }
                let v = value.count == 2 ? Wire.u16(value, 0) : 0xFFFF
                switch prop {
                case 0xDF00: if v == 6 { remote = true; say() } else { broken("state \(v)"); say(0x201C) }
                case 0xDF01 where how.state == 3:
                    if ![3, 5].contains(v) { broken("mode \(v)") }
                    if how.autoSaveModes.contains(v) { gallery = v; say() } else { say(0x201C) }
                case 0xDF23 where how.state == 3: if value != Wire.bytes(UInt32(1)) { broken("version \(Wire.hex(value))") }; say()
                case 0xDF01:
                    let knows = v == 20 ? how.galleryVersion != nil : v == 11 ? remote : v == 2
                    if ![2, 11, 20].contains(v) { broken("gallery \(v)") }
                    if knows && !how.refusesGalleries.contains(v) { gallery = v; say() } else { say(0x201C) }
                case 0xDF22, 0xDF25: if value != Wire.bytes(UInt32(4)) { broken("version \(Wire.hex(value))") }; say()
                case 0xDF28: if value != how.galleryVersion.map({ Wire.bytes($0) }) { broken("version \(Wire.hex(value))") }; say()
                case 0xD226: whole = v; if ![0, 2].contains(v) { broken("whole \(v)") }; say()
                case 0xD227: real = v; if ![0, 1].contains(v) { broken("sizes \(v)") }; say()
                default: broken("sets \(String(prop, radix: 16)) = \(Wire.hex(value))"); say(0x200A)
                }
            case 0x1007: if how.refusesHandles { say(0x2005) } else { say(0x2001, Wire.bytes(UInt32(files.count)) + files.keys.sorted().flatMap { Wire.bytes($0) }) }
            case 0x9050, 0x9053: if gallery == 20 { say(0x2001, [0, 0, 0, 0]) } else { say(0x2005) }
            case 0x9054, 0x9055: if gallery == 20 && !files.isEmpty { say(0x2001, [UInt8](repeating: 1, count: 64)) } else { say(0x2013) }
            case 0x1008:
                guard gallery != 0, let f = files[p.first ?? 0] else { say(0x2009); continue }
                if how.refusesRaw, f.name.hasSuffix("RAF") { say(0x200F); continue }
                if f.name == how.deniesWhole, real == 1 { say(0x200F); continue }
                primed = p[0]
                let thinks = real == 1 || whole == 2 ? how.detailsWhole : how.detailsQuick
                if thinks > 0 { usleep(UInt32(thinks * 1_000_000)) }
                let size = real == 1 ? UInt32(served(f, gallery: gallery, whole: whole).count) : 0x19000
                var b = Wire.join(Wire.bytes(UInt32(0x10001)), Wire.bytes(UInt16(0x3801)), Wire.bytes(UInt16(0)), Wire.bytes(size))
                b += Wire.join(Wire.bytes(UInt16(0x3801)), Wire.bytes(UInt32(f.thumbnail.count)), Wire.bytes(UInt32(160)), Wire.bytes(UInt32(120)))
                b += Wire.join(Wire.bytes(f.width), Wire.bytes(f.height), [UInt8](repeating: 0, count: 18), Wire.string(f.name), Wire.string(f.date), [0],
                               Wire.string(f.name.hasSuffix("MOV") ? "" : "Orientation:\(f.orientation)"))
                if how.misplacesLength { b.replaceSubrange(8..<17, with: Wire.bytes(UInt32(0x10_0000)) + [0] + Wire.bytes(size)) }
                say(0x2001, b)
            case 0x100A:
                guard let f = files[p.first ?? 0] else { say(0x2009); continue }
                if primed != p[0] { continue }  // as described: no answer at all
                say(0x2001, f.thumbnail)
            case 0x101B:
                guard p.count == 3, let f = files[p[0]] else { say(0x2009); continue }
                if primed != p[0] { continue }  // the same as with the miniature
                pieces += 1
                if let n = how.hangsUpAfterPieces, pieces > n, visit <= how.hangsUpVisits ?? .max { return }
                var d = served(f, gallery: gallery, whole: whole)
                if let e = how.endsAt { d = Array(d.prefix(e)) }
                let from = min(Int(p[1]), d.count)
                var to = min(from + Int(p[2]), d.count)
                if how.cutsPieces && to > from { to = from + 1 + random(to - from) }
                var piece = Array(d[from..<to])
                if how.overflowsPiece == pieces { piece += [1, 2, 3] }
                if how.unstable { piece = piece.map { $0 &+ UInt8(truncatingIfNeeded: pieces) } }
                say(0x2001, piece, tid: how.confusesPiece == pieces ? tid + 100 : nil)
            default: broken("unknown order \(String(code, radix: 16))"); say(0x2005)
            }
        }
    }

    // MARK: It calls

    /// What the camera does to find a computer, in PC AUTO SAVE. Gives what it was told at each door, or nil where nobody answered.
    struct Call {
        var ports: Doorbell.Ports, first = "Fujilink", saysItIs = "127.0.0.1", service = "PCAUTOSAVE/1.0", shouts = 3
        /// Asks for this at the computer's door instead of what it should.
        var asksFor: String?
        /// Does not go to the computer's door.
        var forgets = false
    }
    static func call(_ c: Call, register: Bool = false) -> (notified: String?, answered: String?) {
        func address(_ port: UInt16) -> sockaddr_in {
            var a = sockaddr_in()
            (a.sin_family, a.sin_port, a.sin_addr.s_addr) = (sa_family_t(AF_INET), port.bigEndian, inet_addr("127.0.0.1"))
            return a
        }
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        func using<T>(_ a: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
            withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body) }
        }
        func hear(_ fd: Int32) -> String? {
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0), b = [UInt8](repeating: 0, count: 1024)
            guard poll(&p, 1, 1500) > 0 else { return nil }
            let n = Darwin.read(fd, &b, b.count)
            return n > 0 ? String(bytes: b[..<n], encoding: .utf8) : nil
        }
        func say(_ s: String, _ fd: Int32) { _ = Array(s.utf8).withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) } }
        let door = socket(AF_INET, SOCK_STREAM, 0), air = socket(AF_INET, SOCK_DGRAM, 0), port = register ? c.ports.register : c.ports.connect
        defer { Darwin.close(door); Darwin.close(air) }
        var one: Int32 = 1, mine = address(c.ports.camera), theirs = address(port)
        setsockopt(door, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        guard using(&mine, { bind(door, $0, size) }) == 0, listen(door, 2) == 0 else { return (nil, nil) }
        let shout = Array("DISCOVER \(register ? "*" : c.first) HTTP/1.1\r\nMX:3\r\nHOST:192.168.1.255:\(port)\r\nDSCADDR:\(c.saysItIs)\r\nSERVICE:\(c.service)\r\n".utf8)
        for _ in 0..<c.shouts { _ = using(&theirs) { sendto(air, shout, shout.count, 0, $0, size) } }
        var p = pollfd(fd: door, events: Int16(POLLIN), revents: 0)
        guard poll(&p, 1, 1500) > 0 else { return (nil, nil) }
        let guest = accept(door, nil, nil), notified = hear(guest)
        say("HTTP/1.1 200 OK\r\n", guest)
        Darwin.close(guest)
        if c.forgets { return (notified, nil) }
        let there = socket(AF_INET, SOCK_STREAM, 0)
        defer { Darwin.close(there) }
        guard using(&theirs, { connect(there, $0, size) }) == 0 else { return (notified, nil) }
        say((c.asksFor ?? (register ? "REGISTER * HTTP/1.1" : "IMPORT /guest HTTP/1.1")) + "\r\nHOST:192.168.1.2:\(port)\r\nDSCNAME:FUJIFILM-X-T30 II-1234\r\n"
            + (register ? "DSCMODEL:X-T30 II" : "DSCPORT:1") + "\r\n", there)
        return (notified, hear(there))
    }

    /// Looks for this Mac to know it, and then calls it, until it is answered. For trying PC AUTO SAVE without a camera: `state`
    /// has to be 3.
    public func callsThisMac(_ s: CameraSession.Settings) {
        Thread.detachNewThread { [weak self] in
            for register in [true, false] {
                while let self, !self.lock.withLock({ self.down }), Self.call(Call(ports: s.doorbell), register: register).answered == nil { usleep(300_000) }
            }
        }
    }

    /// Without asking for whole photos, the current gallery gives small ones.
    private func served(_ f: File, gallery: UInt16, whole: UInt16) -> [UInt8] {
        if let r = how.alwaysReduced { return r }
        return gallery == 20 && whole != 2 ? Array(f.data.prefix(max(1, f.data.count / 10))) : f.data
    }
}
