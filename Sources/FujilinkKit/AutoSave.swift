import Darwin
import Foundation

/// The function that Fujifilm calls PC AUTO SAVE: the camera joins a Wi-Fi network, looks for the computer that it knows and opens
/// its card to it, RAF files included. Cameras up to 2022 have it. Here it is the camera that calls: this Mac waits for it to ring.
///
/// How it rings was worked out by Daniel Cook (libfuji, MIT License): docs/PROTOCOL.md.
struct Doorbell {
    struct Ports: Sendable {
        /// Where the camera takes the answer; where it looks for a computer that it knows; and where it looks for one to know.
        var camera: UInt16 = 51540, connect: UInt16 = 51541, register: UInt16 = 51542
    }
    enum Ring: Equatable { case register, connect(String) }

    /// The name with which the camera keeps this Mac, and by which it asks for it.
    static let name = "Fujilink"
    static let registered = "HTTP/1.1 200 OK\r\nFOLDER: guest\r\nServiceName: PCAUTOSAVE/1.0\r\n", welcome = "HTTP/1.1 200 OK\r\n"
    static func here(_ camera: String, _ port: UInt16) -> String { "NOTIFY * HTTP/1.1\r\nHOST: \(camera):\(port)\r\nIMPORTER: \(name)\r\n" }

    /// The last thing before the socket, as `Firewall` with the orders: these three texts are all that can be said here.
    static func mayBeSaid(_ b: [UInt8]) -> Bool {
        guard let s = String(bytes: b, encoding: .utf8) else { return false }
        return ["HTTP/1.1 200 OK\r\nFOLDER: guest\r\nServiceName: PCAUTOSAVE/1.0\r\n", "HTTP/1.1 200 OK\r\n"].contains(s)
            || s.range(of: "\\ANOTIFY \\* HTTP/1\\.1\r\nHOST: [0-9]{1,3}(\\.[0-9]{1,3}){3}:[0-9]{1,5}\r\nIMPORTER: Fujilink\r\n\\z", options: .regularExpression) != nil
    }

    /// What a camera shouts to the whole network, if it is that. Whoever shouts has to give its own address: nobody is called at
    /// another's word.
    static func ring(_ b: [UInt8], from: String) -> Ring? {
        guard b.count <= 1024, b.allSatisfy({ $0 < 0x80 }), let s = String(bytes: b, encoding: .ascii) else { return nil }
        let lines = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let first = (lines.first ?? "").split(separator: " ").map(String.init)
        func field(_ k: String) -> String? { lines.first { $0.hasPrefix(k + ":") }.map { $0.dropFirst(k.count + 1).trimmingCharacters(in: .whitespaces) } }
        guard first.count == 3, first[0] == "DISCOVER", first[2] == "HTTP/1.1", field("SERVICE") == "PCAUTOSAVE/1.0", field("DSCADDR") == from else { return nil }
        return first[1] == "*" ? .register : .connect(first[1])
    }

    private let ports: Ports, log: SessionLog, stop: Stop
    private var shouts: [Int32] = [], doors: [Int32] = []

    /// Opens the places where a camera calls. They are open only between this and `close`.
    init(ports: Ports, log: SessionLog, stop: Stop) throws {
        (self.ports, self.log, self.stop) = (ports, log, stop)
        do {
            for p in [ports.connect, ports.register] {
                shouts.append(try Self.place(SOCK_DGRAM, p))
                doors.append(try Self.place(SOCK_STREAM, p))
            }
        } catch {
            close()
            throw error
        }
    }
    func close() { (shouts + doors).forEach { Darwin.close($0) } }

    private static func address(_ host: UInt32, _ port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        (a.sin_len, a.sin_family, a.sin_port, a.sin_addr.s_addr) = (UInt8(MemoryLayout<sockaddr_in>.size), sa_family_t(AF_INET), port.bigEndian, host)
        return a
    }
    private static func with<T>(_ a: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body) }
    }
    private static func text(_ a: sockaddr_in) -> String {
        var (b, i) = ([CChar](repeating: 0, count: Int(INET_ADDRSTRLEN)), a.sin_addr)
        return inet_ntop(AF_INET, &i, &b, socklen_t(b.count)).map { String(cString: $0) } ?? ""
    }
    private static func place(_ kind: Int32, _ port: UInt16) throws -> Int32 {
        let fd = socket(AF_INET, kind, 0)
        guard fd >= 0 else { throw LinkError.cannotConnect(String(cString: strerror(errno))) }
        var one: Int32 = 1, a = address(INADDR_ANY, port)
        if kind == SOCK_STREAM { setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size)) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        guard with(&a, { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }) == 0, kind == SOCK_DGRAM || listen(fd, 4) == 0 else {
            let why = errno
            Darwin.close(fd)
            throw why == EADDRINUSE ? LinkError.occupied(port) : LinkError.cannotConnect(String(cString: strerror(why)))
        }
        return fd
    }

    /// Waits for one of them to have something, for a tenth of a second at most. Throws if the person stops it.
    private func ready(_ fds: [Int32], _ what: Int32 = POLLIN) throws -> Int32? {
        if stop.isSet { throw LinkError.cancelled }
        var p = fds.map { pollfd(fd: $0, events: Int16(what), revents: 0) }
        return poll(&p, nfds_t(p.count), 100) > 0 ? p.first { $0.revents != 0 }?.fd : nil
    }
    private func ready(_ fd: Int32, _ what: Int32 = POLLIN, for seconds: TimeInterval) throws -> Bool {
        let until = Date() + seconds
        while until.timeIntervalSinceNow > 0 { if try ready([fd], what) != nil { return true } }
        return false
    }

    /// Until a camera that knows this Mac calls, and answers it: its address. One that does not know it and looks for a computer is
    /// answered too, and keeps this one; `told` says so, and the wait goes on.
    func wait(_ seconds: TimeInterval, told: () -> Void) throws -> String {
        let until = Date() + seconds
        while until.timeIntervalSinceNow > 0 {
            guard let fd = try ready(shouts) else { continue }
            var b = [UInt8](repeating: 0, count: 2048), a = Self.address(0, 0), n = socklen_t(MemoryLayout<sockaddr_in>.size)
            let r = b.withUnsafeMutableBytes { p in Self.with(&a) { recvfrom(fd, p.baseAddress, p.count, 0, $0, &n) } }
            let from = Self.text(a)
            guard r > 0, Network.isNear(from), let ring = Self.ring(Array(b[..<r]), from: from) else { continue }
            let known = fd == shouts[0]
            guard ring == (known ? .connect(Self.name) : .register) else {
                log.write("a camera looks for another computer")
                continue
            }
            log.write(known ? "a camera looks for this Mac" : "a camera looks for a computer to know")
            do {
                try answer(from, door: doors[known ? 0 : 1], known)
                // it shouts several times, and what was left unread is about what has just been settled
                while let old = try ready(shouts) { _ = recv(old, &b, b.count, 0) }
                if known { return from }
                told()
            } catch LinkError.cancelled { throw LinkError.cancelled } catch { log.write("the camera did not follow: \(error)") }
        }
        throw LinkError.timedOut("a camera that sends its photos")
    }

    /// «Here I am», at the camera's door; then it comes to this Mac's, says what it wants, and is told yes.
    private func answer(_ camera: String, door: Int32, _ known: Bool) throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.cannotConnect(String(cString: strerror(errno))) }
        defer { Darwin.close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var a = Self.address(inet_addr(camera), ports.camera), e: Int32 = 0, n = socklen_t(MemoryLayout<Int32>.size)
        if Self.with(&a, { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }) != 0 {
            guard errno == EINPROGRESS, try ready(fd, POLLOUT, for: 5), getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &n) == 0, e == 0 else {
                throw LinkError.cannotConnect("the camera's door does not open")
            }
        }
        try say(Self.here(camera, ports.camera), fd)
        guard try hear(fd).hasPrefix("HTTP/1.1 200") else { throw LinkError.garbled("the camera does not take the answer") }
        let until = Date() + 30
        while until.timeIntervalSinceNow > 0 {
            guard try ready(door, for: 1) else { continue }
            var who = Self.address(0, 0), m = socklen_t(MemoryLayout<sockaddr_in>.size)
            let guest = Self.with(&who) { accept(door, $0, &m) }
            guard guest >= 0 else { continue }
            defer { Darwin.close(guest) }
            _ = fcntl(guest, F_SETFL, fcntl(guest, F_GETFL) | O_NONBLOCK)
            guard Self.text(who) == camera else { log.write("somebody else knocks"); continue }
            let wants = try hear(guest)
            // its name is not written down: it has a part of the camera's own number
            guard wants.hasPrefix(known ? "IMPORT /" : "REGISTER * ") else { throw LinkError.garbled("the camera asks for something else") }
            return try say(known ? Self.welcome : Self.registered, guest)
        }
        throw LinkError.timedOut("the camera at this Mac's door")
    }

    /// What arrives until there is a silence after a whole line, or the other end hangs up: a kilobyte at most.
    private func hear(_ fd: Int32) throws -> String {
        var all: [UInt8] = []
        let until = Date() + 10
        while until.timeIntervalSinceNow > 0, all.count < 1024 {
            guard try ready([fd]) != nil else { if all.last == 10 { break } else { continue } }
            var b = [UInt8](repeating: 0, count: 1024 - all.count)
            let r = recv(fd, &b, b.count, 0)
            if r <= 0 { break }
            all += b[..<r]
        }
        return String(bytes: all, encoding: .ascii) ?? ""
    }

    private func say(_ s: String, _ fd: Int32) throws {
        let b = Array(s.utf8)
        guard Self.mayBeSaid(b) else { throw LinkError.forbidden("a text that is not one of the three") }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        // a hundred bytes on a connection that has just begun: they go at once or not at all
        guard Darwin.write(fd, b, b.count) == b.count else { throw LinkError.closed }
    }
}

/// The photos of a camera in PC AUTO SAVE. `open` waits for it to call; then it is a conversation as over its own Wi-Fi, with fewer
/// orders. There are no miniatures in it.
public final class AutoSaveSession: PhotoSource, @unchecked Sendable {
    public let log: SessionLog
    public let stop = Stop()
    private var camera: CameraSession?
    private let settings: CameraSession.Settings

    public init(settings: CameraSession.Settings = .init(), log: SessionLog) { (self.settings, self.log) = (settings, log) }

    public var cameraName: String { camera?.cameraName ?? "" }
    public var handles: [UInt32] { camera?.handles ?? [] }
    public var onTheCard: Int { camera?.onTheCard ?? 0 }
    public func known(_ handle: UInt32) -> Item? { nil }

    public func open(progress: (CameraSession.Step) -> Void) throws {
        do {
            progress(.waitingToBeCalled)
            let bell = try Doorbell(ports: settings.doorbell, log: log, stop: stop)
            defer { bell.close() }
            var s = settings
            s.host = try bell.wait(settings.callTimeout) { progress(.registered) }
            let c = CameraSession(settings: s, log: log, stop: stop)
            camera = c
            try c.open(progress: progress)
        } catch {
            close()
            throw error
        }
    }

    private func there() throws -> CameraSession { if let camera { return camera } else { throw LinkError.closed } }
    public func info(_ handle: UInt32, realSize: Bool) throws -> Item { try there().info(handle, realSize: realSize) }
    public func glance(_ handle: UInt32) throws -> (item: Item, thumbnail: Data?) { try there().glance(handle) }
    public func read(_ wanted: Item, after had: (count: Int, tail: [UInt8]), progress: (Int, Int) -> Void, write: (Data) throws -> Void) throws {
        try there().read(wanted, after: had, progress: progress, write: write)
    }
    public func stillHere() throws { try there().stillHere() }
    public func close() {
        if let camera { camera.close() } else { stop.lower() }
    }
}
