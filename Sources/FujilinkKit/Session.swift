import Foundation

/// A photo or a film on the camera's card.
public struct Item: Equatable, Sendable, Identifiable {
    public var id: UInt32 { handle }
    public let handle: UInt32
    public let name: String
    /// The length of the file, or nil when the camera gives a placeholder instead.
    public let size: Int?
    /// Of a card in the Mac, whose times are read with the zone that the Mac has then. Over Wi-Fi they are always in UTC.
    let fromCard: Bool
    public let taken: Date?
    public let pixels: (width: UInt32, height: UInt32)
    /// How the camera was held, with EXIF's numbers: 1 lying down, 6 and 8 on its sides, 3 upside down.
    public let orientation: Int
    /// How long a film lasts, when it has been looked at inside.
    public internal(set) var seconds: Double?
    /// Width over height as the file itself says, for a miniature with black bars whose photo has no known size.
    public internal(set) var shape: Double?

    public static func == (a: Item, b: Item) -> Bool {
        a.handle == b.handle && a.name == b.name && a.size == b.size && a.taken == b.taken && a.pixels == b.pixels
            && a.orientation == b.orientation && a.seconds == b.seconds
    }

    /// Whether it is the same photo, seen at two moments: its number may have changed, and its length and how it was held be known
    /// only once.
    public func isSame(as o: Item) -> Bool { name == o.name && taken == o.taken && pixels == o.pixels && (size == nil || o.size == nil || size == o.size) }

    /// By the name, which is what its owner sees: some cameras say that everything is a JPEG.
    public enum Kind: String, CaseIterable, Sendable { case jpeg = "JPEG", heif = "HEIF", raw = "RAF", film }
    public var kind: Kind {
        switch (name as NSString).pathExtension.uppercased() {
        case "RAF": return .raw
        case "MOV", "MP4", "AVI": return .film
        case "HIF", "HEIF", "HEIC": return .heif
        default: return .jpeg
        }
    }

    /// Reads the camera's description of a file (PTP's ObjectInfo). Nil if it is cut short.
    init?(handle: UInt32, info b: [UInt8], realSize: Bool) {
        var i = 52
        guard b.count > i, let name = Wire.readString(b, &i) else { return nil }
        self.handle = handle
        self.name = Self.safeName(name, handle: handle)
        size = realSize ? Int(Self.length(b)) : nil
        fromCard = false
        pixels = (Wire.u32(b, 26), Wire.u32(b, 30))
        taken = Wire.readString(b, &i).flatMap(Self.date)
        // after the date of its last change, which it leaves empty: «Orientation:8». Films do not have it
        _ = Wire.readString(b, &i)
        let words = Wire.readString(b, &i) ?? "", mark = "Orientation:"
        orientation = words.hasPrefix(mark) ? Int(words.dropFirst(mark.count)).flatMap { (1...8).contains($0) ? $0 : nil } ?? 1 : 1
    }

    /// A file that the camera told of another day.
    init(handle: UInt32, remembered f: CardMemory.File) {
        (self.handle, name, size, taken, fromCard) = (handle, Self.safeName(f.name, handle: handle), nil, f.taken, false)
        (pixels, orientation) = ((f.width, f.height), (1...8).contains(f.orientation) ? f.orientation : 1)
    }

    /// A file of a card. How the camera was held comes with its miniature.
    init(handle: UInt32, file f: CardFile, orientation: Int = 1) {
        (self.handle, name, size, taken, pixels, self.orientation, fromCard) = (handle, Self.safeName(f.name, handle: handle), f.size, f.date, f.pixels, orientation, true)
    }
    func held(_ way: Int, _ inside: Inside?) -> Item {
        var i = Item(handle: handle, file: CardFile(name: name, size: size ?? 0, date: taken, pixels: pixels), orientation: (1...8).contains(way) ? way : 1)
        (i.seconds, i.shape) = (inside?.seconds, inside?.shape)
        return i
    }

    /// The length of the file. Some cameras put 0 or 1 MiB in its place, and the length five bytes later (seen by two other
    /// projects). If it were read wrong, the copy would not end where a photo ends and would be discarded.
    static func length(_ b: [UInt8]) -> UInt32 {
        let said = Wire.u32(b, 8)
        return said == 0 || (said == 0x10_0000 && b[12] == 0) ? Wire.u32(b, 13) : said
    }

    /// The camera's name for the file if it is a plain one; anything that could go to another folder is not used.
    static func safeName(_ s: String, handle: UInt32) -> String {
        let plain = s.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_-.".unicodeScalars.contains($0)) }
        return plain && !s.isEmpty && !s.hasPrefix(".") && s.count <= 64 ? s : "photo-\(handle)"
    }

    /// «20261222T141429». It has no time zone; on an X-T30 II it is UTC: the photo of that moment says 16:14:29 +02:00 inside.
    static func date(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        f.timeZone = TimeZone(identifier: "UTC")
        f.isLenient = false
        return f.date(from: String(s.prefix(15)))
    }
}

/// A conversation with a camera, from the greeting to the goodbye. Blocks the thread that calls it, and takes one call at a
/// time; only `stop` may be used meanwhile, from any thread.
public final class CameraSession: @unchecked Sendable {
    public struct Settings: Sendable {
        public var host = Network.cameraAddress
        public var port = Network.commandPort
        /// What the camera shows its owner when it asks whether to accept.
        public var name = "Fujilink"
        public var connectTimeout: TimeInterval = 8
        public var answerTimeout: TimeInterval = 10
        public var pieceTimeout: TimeInterval = 30
        /// The owner has to press OK on the camera: time to find the button.
        public var acceptTimeout: TimeInterval = 120
        public var settle: TimeInterval = 0.5
        /// Between one question and the next while the camera is busy or waits for its owner.
        public var pollEvery: TimeInterval = 0.3
        /// Nil lets the camera's own versions choose, and tries the other if it says no.
        public var gallery: Order.Gallery?
        /// How long to wait for a camera in PC AUTO SAVE to call.
        public var callTimeout: TimeInterval = 900
        var doorbell = Doorbell.Ports()
        public init() {}
    }
    /// `listing`: macOS is going through a card's files, and how many of a hundred it has done; it says nothing of the first half.
    public enum Step: Hashable, Sendable { case waitingToBeCalled, registered, connecting, greeting, waitingForOK, openingGallery, listing(Int), ready }

    public let log: SessionLog
    public let stop: Stop
    public private(set) var cameraName = ""
    public private(set) var gallery: Order.Gallery?
    /// Newest first.
    public private(set) var handles: [UInt32] = []
    private let link: Link
    private let settings: Settings
    private var realSizes = false, wholePhotos = false

    /// It was the camera that called, in PC AUTO SAVE: another way in, and no miniatures.
    private var called = false

    public init(settings: Settings = Settings(), log: SessionLog, stop: Stop = Stop()) {
        self.settings = settings
        self.log = log
        self.stop = stop
        link = Link(log: log, stop: stop)
    }

    /// The file whose details were the last thing asked for: only then does the camera answer about its contents.
    private var described: UInt32?

    @discardableResult private func send(_ o: Order, timeout: TimeInterval) throws -> [UInt8] {
        let b = try link.send(o, timeout: timeout)
        switch o {
        case let .info(h): described = h
        case .part: break
        default: described = nil
        }
        return b
    }

    // MARK: Opening

    /// The first contact with a camera model nobody has tried: introduces itself, reads what the camera says of itself and
    /// leaves. It moves no switch, so it opens no gallery.
    public func lookOnly(progress: (Step) -> Void = { _ in }) throws -> [(name: String, value: [UInt8]?)] {
        defer { close() }
        let state = try greetAndWait(progress)
        var out: [(String, [UInt8]?)] = [("camera", Array(cameraName.utf8)), ("state", Wire.bytes(state)), ("events", try value(.events))]
        for p in [Order.Property.imageVersion, .objectVersion, .remoteVersion, .remoteObjectVersion, .galleryVersion, .objectCount] {
            out.append((String(format: "%@ %04X", "\(p)", p.rawValue), try value(p)))
        }
        return out
    }

    /// What one way of opening the card shows: for finding out which one gives the RAF files of a camera.
    public struct Offer: Sendable {
        /// The files it lists, those the camera says that there are, and those of the plain list (nil: it says no).
        public var listed = 0, onTheCard: UInt32 = 0, plainList: Int?
        /// What was looked at: the camera's number, its name and the kind it says it is (3801 a JPEG, B103 a RAF), or why not.
        public var seen: [(handle: UInt32, what: String)] = []
        /// The first RAF, if there is one among them.
        public var raw: Item?
    }

    /// Looks at both ends of the list, and at numbers that the list leaves out, if the camera says that there are more files. It
    /// only uses the orders of any session. Call it after `open`.
    public func offer(looking n: Int = 12) throws -> Offer {
        try news()
        var o = Offer(listed: handles.count, onTheCard: known[0xD222] ?? 0)
        do { o.plainList = Self.list(try send(.handles, timeout: settings.pieceTimeout))?.count } catch let e as LinkError where !e.endsTheConnection { log.write("the plain list: \(e)") }
        var ask = Array(handles.prefix(n)) + handles.suffix(n)
        // the files of the card are numbered from 1: those that the list leaves out
        if o.onTheCard > 0, o.onTheCard < 100_000 {
            let listed = Set(handles), out = (1...o.onTheCard).filter { !listed.contains($0) }
            ask += out.prefix(4) + out.dropFirst(out.count / 2).prefix(2) + out.suffix(2)
        }
        var done = Set<UInt32>(), refused: [UInt32] = []
        for h in ask where done.insert(h).inserted {
            if stop.isSet { throw LinkError.cancelled }
            do {
                try setWholePhotos(false)
                try setRealSizes(false)
                let b = try send(.info(h), timeout: settings.answerTimeout)
                guard let item = Item(handle: h, info: b, realSize: false) else { o.seen.append((h, "\(b.count) bytes")); continue }
                o.seen.append((h, String(format: "%@ %04X", item.name, Wire.u16(b, 4))))
                if o.raw == nil, item.kind == .raw { o.raw = item }
            } catch let e as LinkError where !e.endsTheConnection {
                o.seen.append((h, "\(e)"))
                refused.append(h)
            }
        }
        // the refused ones again, with the switches as for copying; and two numbers past the end, to tell «not for you» from
        // «there is no such file»
        for h in refused.prefix(8) + [o.onTheCard + 1, o.onTheCard + 50] {
            if stop.isSet { throw LinkError.cancelled }
            do {
                let item = try info(h)
                o.seen.append((h, "as for copying: \(item.name), \(item.size ?? 0) bytes"))
                if o.raw == nil, item.kind == .raw { o.raw = item }
            } catch let e as LinkError where !e.endsTheConnection { o.seen.append((h, "as for copying: \(e)")) }
        }
        return o
    }

    public func open(progress: (Step) -> Void = { _ in }) throws {
        do {
            let state = try greetAndWait(progress)
            progress(.openingGallery)
            try openGallery(state: state)
            progress(.ready)
        } catch {
            close()
            throw error
        }
    }

    private func greetAndWait(_ progress: (Step) -> Void) throws -> UInt32 {
        progress(.connecting)
        try reach()
        progress(.greeting)
        cameraName = try link.greet(name: settings.name, timeout: settings.answerTimeout, pause: settings.settle)
        log.write("camera: \(SessionLog.withoutSerial(cameraName))")
        // an order right after the greeting gets no answer
        try link.pause(settings.settle)
        do { try send(.openSession, timeout: settings.answerTimeout) } catch LinkError.answered(0x201E, _) {}
        return try waitForAccess(progress)
    }

    /// Knocks until somebody answers: the camera takes a moment to listen, and the first time macOS keeps the program out
    /// until its owner says that it may use the local network.
    private func reach() throws {
        let until = Date() + settings.connectTimeout
        while true {
            do { return try link.connect(host: settings.host, port: settings.port, timeout: max(0.1, until.timeIntervalSinceNow)) } catch let e as LinkError {
                guard case .cannotConnect = e, until.timeIntervalSinceNow > 1 else { throw e }
                log.write("\(e); again")
                try link.pause(1)
            }
        }
    }

    /// The camera's news: pairs of property and value.
    static func events(_ b: [UInt8]) -> [UInt16: UInt32] {
        guard b.count >= 2 else { return [:] }
        var out: [UInt16: UInt32] = [:]
        for k in 0..<Int(Wire.u16(b, 0)) where 2 + 6 * k + 6 <= b.count { out[Wire.u16(b, 2 + 6 * k)] = Wire.u32(b, 4 + 6 * k) }
        return out
    }

    private var known: [UInt16: UInt32] = [:]
    /// How many files the camera says that there are on the card, also those that it does not give.
    public var onTheCard: Int { Int(known[0xD222] ?? 0) }
    @discardableResult private func news() throws -> [UInt16: UInt32] {
        let e = Self.events(try send(.read(.events), timeout: settings.answerTimeout))
        known.merge(e) { $1 }
        return e
    }

    private func waitForAccess(_ progress: (Step) -> Void) throws -> UInt32 {
        let until = Date() + settings.acceptTimeout
        var told = false
        while true {
            try news()
            if let s = known[0xDF00], s != 0 { return s }
            if !told { progress(.waitingForOK); told = true }
            if until.timeIntervalSinceNow <= 0 { throw LinkError.timedOut("OK on the camera") }
            try link.pause(settings.pollEvery)
        }
    }

    /// The value of a property, or nil if this camera does not have it.
    private func value(_ p: Order.Property) throws -> [UInt8]? {
        do {
            let v = try send(.read(p), timeout: settings.answerTimeout)
            return v.isEmpty ? nil : v
        } catch LinkError.answered { return nil }
    }

    private func openGallery(state: UInt32) throws {
        if state == 3 { return try openAutoSave() }
        _ = try value(.imageVersion)
        let object = try value(.objectVersion)
        let remote = try value(.remoteVersion)
        let current = try value(.galleryVersion)
        // The state the camera is in, and the versions it has, say which gallery it knows. If it says no to the first, the
        // next; a camera that stops answering is not insisted on: the connection ends.
        var order: [Order.Gallery]
        if let only = settings.gallery { order = [only] } else if state != 6 { order = [.all] } else {
            let knowsCurrent = remote.map { $0.count == 4 && Wire.u32($0, 0) >= 0x2_0007 } ?? false
            order = knowsCurrent && current != nil ? [.current, .remote, .all] : [.remote, .all]
        }
        var refusal: Error = LinkError.answered(0, "no gallery")
        while !order.isEmpty {
            let g = order.removeFirst()
            do {
                switch g {
                case .current: try openCurrentGallery(version: current)
                case .remote: try openRemoteGallery()
                case .all: try openWholeGallery(version: object)
                }
                gallery = g
                log.write("gallery \(g.rawValue): \(handles.count) files")
                try putNewestFirst()
                return
            } catch let e as LinkError where !e.endsTheConnection {
                log.write("gallery \(g.rawValue) no: \(e)")
                refusal = e
            }
        }
        throw refusal
    }

    /// Which end of the list is the newest depends on the camera (an X-T30 II gives the lowest numbers to the newest photos,
    /// though one would expect the opposite): the dates of its two ends say it.
    private func putNewestFirst() throws {
        func taken(_ h: UInt32) throws -> Date? {
            do { return try info(h, realSize: false).taken } catch let e as LinkError where !e.endsTheConnection { return nil }
        }
        guard handles.count > 1, let first = try taken(handles[0]), let last = try taken(handles[handles.count - 1]) else { return }
        if first < last { handles.reverse() }
        log.write("from \(Copier.day(max(first, last))) to \(Copier.day(min(first, last)))\(first < last ? ", the other way round" : "")")
    }

    /// What Fujifilm's current phone app opens.
    private func openCurrentGallery(version: [UInt8]?) throws {
        // the camera may ask its owner before answering this one
        try send(.set(.gallery(.current)), timeout: settings.acceptTimeout)
        if let version { try send(.set(.agree(.gallery, version)), timeout: settings.answerTimeout) }
        try send(.set(.wholePhotos(false)), timeout: settings.answerTimeout)
        try send(.set(.realSizes(false)), timeout: settings.answerTimeout)
        do {
            try send(.galleryFirstInfo, timeout: settings.pieceTimeout)
            try send(.galleryFirstThumbnail, timeout: settings.pieceTimeout)
        } catch LinkError.answered { log.write("the gallery has no first photo") }
        try send(.galleryFilters, timeout: settings.pieceTimeout)
        _ = try value(.galleryState)
        try send(.galleryDates, timeout: settings.pieceTimeout)
        _ = try value(.filteredCount)
        if let b = try value(.filteredHandles), let list = Self.list(b) { handles = list } else { handles = try allHandles() }
    }

    private func openRemoteGallery() throws {
        try send(.set(.remoteAccess), timeout: settings.answerTimeout)
        try news()
        try send(.set(.gallery(.remote)), timeout: settings.acceptTimeout)
        try news()
        if let v = try value(.remoteObjectVersion) { try send(.set(.agree(.remoteObject, v)), timeout: settings.answerTimeout) }
        try news()
        handles = try allHandles()
    }

    private func openWholeGallery(version: [UInt8]?) throws {
        try send(.set(.gallery(.all)), timeout: settings.acceptTimeout)
        try news()
        if let version { try send(.set(.agree(.object, version)), timeout: settings.answerTimeout) }
        handles = try allHandles()
    }

    /// A camera in PC AUTO SAVE: it numbers from 1 the files that it wants to give, RAF included. What goes in `mode` has two
    /// possible values, and which one a camera takes is not known beforehand: 3, its own state, as with the others; or 5.
    private func openAutoSave() throws {
        called = true
        do { try send(.set(.autoSave(.itsState)), timeout: settings.acceptTimeout) } catch let e as LinkError where !e.endsTheConnection {
            log.write("mode 3 no: \(e)")
            try send(.set(.autoSave(.remote)), timeout: settings.acceptTimeout)
        }
        try news()
        if let v = try value(.autoSaveVersion) { try send(.set(.agree(.autoSave, v)), timeout: settings.answerTimeout) }
        try setRealSizes(true)
        let n = known[0xD222] ?? 0
        guard n < 100_000 else { throw LinkError.garbled("\(n) files") }
        handles = n == 0 ? [] : (1...n).map { $0 }
        log.write("PC AUTO SAVE: \(n) files")
        try putNewestFirst()
    }

    /// A PTP list: how many, then each one. Nil if it does not add up.
    static func list(_ b: [UInt8]) -> [UInt32]? {
        guard b.count >= 4 else { return nil }
        let n = Int(Wire.u32(b, 0))
        guard b.count >= 4 + 4 * n else { return nil }
        return (0..<n).map { Wire.u32(b, 4 + 4 * $0) }
    }

    private func allHandles() throws -> [UInt32] {
        do {
            if let list = Self.list(try send(.handles, timeout: settings.pieceTimeout)) { return list }
        } catch let LinkError.answered(code, _) { log.write(String(format: "no list of files: %04X", code)) }
        // Earlier cameras number the files of the card from 1 and only say how many there are.
        guard let n = known[0xD222], n > 0, n < 100_000 else { return [] }
        log.write("files taken as 1…\(n)")
        return (1...n).map { $0 }
    }

    // MARK: Files

    private func setRealSizes(_ on: Bool) throws {
        if realSizes == on { return }
        try send(.set(.realSizes(on)), timeout: settings.answerTimeout)
        realSizes = on
    }

    /// Only the current gallery has this switch; without it, it gives small copies and their lengths.
    private func setWholePhotos(_ on: Bool) throws {
        if wholePhotos == on || gallery != .current { return }
        try send(.set(.wholePhotos(on)), timeout: settings.answerTimeout)
        wholePhotos = on
    }

    /// The details of a file. With its real length they take the camera long (0.6 s a photo on an X-T30 II), so that is for
    /// copying; to look at the card, without it.
    public func info(_ handle: UInt32, realSize: Bool = true) throws -> Item {
        try setWholePhotos(realSize)
        try setRealSizes(realSize || called)
        let b = try send(.info(handle), timeout: settings.answerTimeout)
        guard let item = Item(handle: handle, info: b, realSize: realSize || called) else { throw LinkError.garbled("details of \(handle): \(b.count) bytes") }
        return item
    }

    /// What there is to see of a file: its details without the length, and the camera's miniature (a small JPEG), or nil if it
    /// has none or it is not a small photo. Together, because on current cameras asking for the miniature without the details
    /// just before never gets an answer.
    public func glance(_ handle: UInt32) throws -> (item: Item, thumbnail: Data?) {
        let item = try info(handle, realSize: false)
        if called { return (item, nil) }
        do {
            let b = try send(.thumbnail(handle), timeout: settings.pieceTimeout)
            return (item, FileCheck.isSmall(Data(b)) ? Data(b) : nil)
        } catch LinkError.answered { return (item, nil) }
    }

    /// Reads a file whole and gives it in order, piece by piece, to `write`. It must end up as long as the camera says.
    /// `had`: the bytes that arrived before a cut, and the last ones of them (511, or all if there are fewer), which have to be the
    /// same as the camera's: otherwise it is not the same file.
    public func read(_ wanted: Item, after had: (count: Int, tail: [UInt8]) = (0, []), progress: (Int, Int) -> Void = { _, _ in }, write: (Data) throws -> Void) throws {
        let handle = wanted.handle, item = described == handle && wanted.size != nil ? wanted : try info(handle)
        guard let size = item.size, size > 0 else { throw LinkError.garbled("\(item.name) has no length") }
        guard had.count <= size, had.tail.count == min(511, had.count) else { throw LinkError.garbled("\(item.name) is shorter than what had arrived") }
        var done = had.count
        /// The last bytes received, to check the overlap when the camera cuts a piece short.
        var tail = had.tail
        var short = 0
        while done < size {
            if stop.isSet { throw LinkError.cancelled }
            // Pieces start on a multiple of 512: elsewhere these cameras are some forty times slower. If one comes so short
            // that it adds nothing, the next is asked for from the exact byte.
            let from = short == 0 ? done / 512 * 512 : done, back = done - from
            let want = min(Int(Order.window), size - from)
            let b = try send(.part(handle, offset: UInt32(from), length: UInt32(want)), timeout: settings.pieceTimeout)
            guard b.count <= want else { throw LinkError.garbled("\(item.name): more bytes than asked for") }
            guard b.count > back else {
                short += 1
                if short < 3 { continue }
                throw LinkError.garbled("\(item.name) stops at \(done) of \(size) bytes")
            }
            guard back == 0 || Array(b[..<back]) == Array(tail.suffix(back)) else {
                throw LinkError.garbled("\(item.name) changed while it was being read")
            }
            short = 0
            try write(Data(b[back...]))
            done = from + b.count
            tail = Array((tail + b[back...]).suffix(511))
            progress(done, size)
        }
    }

    /// Reads the camera's news, so that it does not take us for gone.
    public func stillHere() throws { try news() }

    // MARK: The end

    /// Leaves the switches as they were and says goodbye. Safe to call more than once and after a failure.
    public func close() {
        stop.lower()
        if link.usable {
            try? setWholePhotos(false)
            try? setRealSizes(false)
            _ = try? send(.closeSession, timeout: 3)
        }
        link.close()
    }
    deinit { link.close() }
}
