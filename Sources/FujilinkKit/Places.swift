import Foundation
import ImageIO

/// Where somebody was and when, as a telephone or a watch keeps it: a GPX file. The camera is not asked nor told anything of this:
/// the photos that are already on the Mac get the place where the person was when they were taken.
public struct Track: Sendable {
    public struct Point: Equatable, Sendable {
        public var time: Date, latitude: Double, longitude: Double, height: Double?
    }
    public let points: [Point]
    public enum Problem: Error, Equatable, Sendable { case unreadable, noTimes }

    /// Two points tell where somebody was between them if they are this close, in time or in space: a telephone that does not move notes nothing.
    static let gap: TimeInterval = 300, still = 200.0
    /// Beyond the ends, and in larger holes, the nearest point says it only for this long.
    static let reach: TimeInterval = 120

    public init(_ points: [Point]) { self.points = points.sorted { $0.time < $1.time } }
    public init(gpx url: URL) throws {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber, size.intValue < 200_000_000,
              let d = try? Data(contentsOf: url) else { throw Problem.unreadable }
        try self.init(gpx: d)
    }
    public init(gpx d: Data) throws {
        let reader = GPXReader(), p = XMLParser(data: d)
        p.delegate = reader
        guard p.parse(), reader.isGPX else { throw Problem.unreadable }
        guard !reader.points.isEmpty else { throw Problem.noTimes }
        self.init(reader.points)
    }

    public func place(at t: Date) -> Point? {
        var (lo, hi) = (0, points.count)
        while lo < hi { let m = (lo + hi) / 2; if points[m].time < t { lo = m + 1 } else { hi = m } }
        let after = lo < points.count ? points[lo] : nil, before = lo > 0 ? points[lo - 1] : nil
        if let a = before, let b = after, b.time.timeIntervalSince(a.time) <= Self.gap || Self.metres(a, b) <= Self.still {
            let f = t.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
            // the short way round, also across the line where the longitudes change sign
            var turn = b.longitude - a.longitude
            if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
            var x = a.longitude + turn * f
            if x > 180 { x -= 360 } else if x < -180 { x += 360 }
            let h = a.height.flatMap { u in b.height.map { u + ($0 - u) * f } }
            return Point(time: t, latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: x, height: h)
        }
        let near = [before, after].compactMap { $0 }.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }
        guard let n = near, abs(n.time.timeIntervalSince(t)) <= Self.reach else { return nil }
        return Point(time: t, latitude: n.latitude, longitude: n.longitude, height: n.height)
    }

    static func metres(_ a: Point, _ b: Point) -> Double {
        let r = Double.pi / 180, u = (b.latitude - a.latitude) * r / 2, v = (b.longitude - a.longitude) * r / 2
        let h = sin(u) * sin(u) + cos(a.latitude * r) * cos(b.latitude * r) * sin(v) * sin(v)
        return 12_742_000 * asin(min(1, sqrt(h)))
    }
}

private final class GPXReader: NSObject, XMLParserDelegate {
    var points: [Track.Point] = [], isGPX = false
    private var here: (Double, Double)?, time: Date?, height: Double?, text = ""
    private let whole = ISO8601DateFormatter(), parts: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    private func name(_ s: String) -> String { s.split(separator: ":").last.map(String.init) ?? s }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        text = ""
        switch name(e) {
        case "gpx": isGPX = true
        case "trkpt":
            (here, time, height) = (nil, nil, nil)
            if let y = a["lat"].flatMap(Double.init), let x = a["lon"].flatMap(Double.init), abs(y) <= 90, abs(x) <= 180 { here = (y, x) }
        default: break
        }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if text.count < 100 { text += s } }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name(e) {
        case "time" where time == nil: time = whole.date(from: t) ?? parts.date(from: t)
        case "ele" where height == nil: height = Double(t).flatMap { $0.isFinite ? $0 : nil }
        case "trkpt":
            if let h = here, let t = time { points.append(.init(time: t, latitude: h.0, longitude: h.1, height: height)) }
            here = nil
        default: break
        }
    }
}

/// Notes on the photos where they were taken. In the camera's JPEGs there is empty room, filled with a pattern, after the miniature: the
/// place goes there, and neither the length of the file nor any other byte changes but the four that say where the notes begin. For any
/// other photo it goes in a file beside it (.xmp), where Lightroom and other programs look for it.
public enum Places {
    public enum Outcome: Equatable, Sendable { case noted, beside, hadOne, away, undated, failed }
    public struct Tally: Equatable, Sendable {
        public var noted = 0, beside = 0, hadOne = 0, away = 0, undated = 0, failed = 0
        mutating func count(_ o: Outcome) {
            switch o {
            case .noted: noted += 1
            case .beside: beside += 1
            case .hadOne: hadOne += 1
            case .away: away += 1
            case .undated: undated += 1
            case .failed: failed += 1
            }
        }
    }

    /// On the photos of a folder that Fujilink has copied. Nobody else's are touched.
    public static func add(_ track: Track, to folder: URL, log: SessionLog, stop: Stop, progress: (Int, Int) -> Void = { _, _ in }) -> Tally {
        let ours = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { ["jpg", "jpeg", "raf", "hif", "heif", "heic"].contains($0.pathExtension.lowercased()) && Copier.isOurs($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var tally = Tally()
        for (i, u) in ours.enumerated() {
            if stop.isSet { break }
            progress(i, ours.count)
            tally.count(add(track, to: u))
        }
        log.write("places: \(tally)")
        return tally
    }

    static func add(_ track: Track, to photo: URL) -> Outcome {
        guard let when = FileCheck.taken(photo) else { return .undated }
        if location(photo) != nil { return .hadOne }
        guard let p = track.place(at: when.moment) else { return .away }
        if ["jpg", "jpeg"].contains(photo.pathExtension.lowercased()), let r = room(photo), bytes(p, r).count <= r.free.count { return write(p, in: photo, r) ? .noted : .failed }
        let note = photo.deletingPathExtension().appendingPathExtension("xmp")
        // one that is there may be the work of another program
        if FileManager.default.fileExists(atPath: note.path) { return .hadOne }
        return (try? Data(xmp(p).utf8).write(to: note, options: .withoutOverwriting)) != nil ? .beside : .failed
    }

    static func location(_ u: URL) -> (latitude: Double, longitude: Double)? {
        guard let g = FileCheck.notes(u)?[kCGImagePropertyGPSDictionary] as? [CFString: Any], let y = g[kCGImagePropertyGPSLatitude] as? Double,
              let x = g[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        return (g[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -y : y, g[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -x : x)
    }

    // MARK: The empty room in a JPEG

    /// Where the notes of a photo are, and where in them there is nothing. All the places are counted from the beginning of the notes.
    struct Room { var notes: Int, little: Bool, first: Int, directory: [UInt8], next: [UInt8], free: Range<Int> }

    static func room(_ u: URL) -> Room? {
        guard let f = try? FileHandle(forReadingFrom: u), let d = try? f.read(upToCount: 200_000) else { return nil }
        return room([UInt8](d))
    }
    static func room(_ b: [UInt8]) -> Room? {
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 10 <= b.count, b[i] == 0xFF, b[i + 1] != 0xDA {
            let n = Int(b[i + 2]) << 8 | Int(b[i + 3])
            if b[i + 1] == 0xE1, Array(b[(i + 4)..<(i + 10)]) == [0x45, 0x78, 0x69, 0x66, 0, 0] {
                guard n >= 16, i + 2 + n <= b.count else { return nil }
                return room(notes: Array(b[(i + 10)..<(i + 2 + n)]), at: i + 10)
            }
            i += 2 + n
        }
        return nil
    }

    private static func room(notes t: [UInt8], at: Int) -> Room? {
        let little = t[0] == 0x49
        guard t[0] == t[1], little || t[0] == 0x4D else { return nil }
        func number(_ o: Int, _ n: Int) -> Int? {
            guard o >= 0, o + n <= t.count else { return nil }
            return (little ? t[o..<(o + n)].reversed() : Array(t[o..<(o + n)])).reduce(0) { $0 << 8 | Int($1) }
        }
        guard number(2, 2) == 42, let first = number(4, 4) else { return nil }
        // until where there is something, following every directory
        var end = 8, pending = [first], seen = Set<Int>(), miniature: (Int?, Int?) = (nil, nil), directory: [UInt8] = [], next: [UInt8] = []
        while let o = pending.popLast() {
            guard seen.insert(o).inserted, seen.count < 10, let k = number(o, 2), k > 0, let after = number(o + 2 + 12 * k, 4) else { return nil }
            end = max(end, o + 6 + 12 * k)
            if o == first { directory = Array(t[(o + 2)..<(o + 2 + 12 * k)]); next = Array(t[(o + 2 + 12 * k)..<(o + 6 + 12 * k)]) }
            if after != 0 { pending.append(after) }
            for j in 0..<k {
                let e = o + 2 + 12 * j
                guard let tag = number(e, 2), let kind = number(e + 2, 2), let count = number(e + 4, 4), let v = number(e + 8, 4) else { return nil }
                switch tag {
                case 0x8769, 0x8825, 0xA005: pending.append(v)
                case 0x201: miniature.0 = v
                case 0x202: miniature.1 = v
                default:
                    let each = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8][kind]
                    guard let each, count < t.count else { return nil }
                    if each * count > 4 { end = max(end, v + each * count) }
                }
            }
        }
        if let a = miniature.0, let n = miniature.1 { end = max(end, a + n) }
        guard end <= t.count else { return nil }
        // empty only if it is all of the pattern with which the camera fills it: 00 80 01 81 … 7F FF, and again
        for i in end..<t.count where Int(t[i]) != ((i - end) / 2) % 128 + ((i - end) % 2) * 128 { return nil }
        return Room(notes: at, little: little, first: first, directory: directory, next: next, free: (end + end % 2)..<t.count)
    }

    /// What goes in the empty room: the first directory again, with one line more, and the place.
    static func bytes(_ p: Track.Point, _ r: Room) -> [UInt8] {
        func n(_ v: Int, _ size: Int) -> [UInt8] { let b = (0..<size).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }; return r.little ? b : b.reversed() }
        func line(_ tag: Int, _ kind: Int, _ count: Int, _ v: [UInt8]) -> [UInt8] { n(tag, 2) + n(kind, 2) + n(count, 4) + v + [UInt8](repeating: 0, count: 4 - v.count) }
        // without the one it could have, empty
        let old = stride(from: 0, to: r.directory.count, by: 12).map { Array(r.directory[$0..<($0 + 12)]) }
        func tag(_ l: [UInt8]) -> Int { r.little ? Int(l[0]) | Int(l[1]) << 8 : Int(l[0]) << 8 | Int(l[1]) }
        let kept = old.filter { tag($0) != 0x8825 }, start = r.free.lowerBound, place = start + 6 + 12 * (kept.count + 1)
        let lines = (kept + [line(0x8825, 4, 1, n(place, 4))]).sorted { tag($0) < tag($1) }
        var out = n(lines.count, 2) + lines.flatMap { $0 } + r.next

        // degrees, minutes and seconds with four decimals: a centimetre
        func angle(_ v: Double) -> [UInt8] {
            let s = Int((abs(v) * 3600 * 10_000).rounded())
            return n(s / 36_000_000, 4) + n(1, 4) + n(s / 600_000 % 60, 4) + n(1, 4) + n(s % 600_000, 4) + n(10_000, 4)
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let c = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: p.time)
        let day = Array(String(format: "%04d:%02d:%02d", c.year!, c.month!, c.day!).utf8) + [0], datum = Array("WGS-84".utf8) + [0]
        var values: [(tag: Int, kind: Int, count: Int, bytes: [UInt8])] = [
            (0, 1, 4, [2, 3, 0, 0]), (1, 2, 2, [p.latitude < 0 ? 0x53 : 0x4E, 0]), (2, 5, 3, angle(p.latitude)),
            (3, 2, 2, [p.longitude < 0 ? 0x57 : 0x45, 0]), (4, 5, 3, angle(p.longitude)),
        ]
        if let h = p.height, abs(h) < 100_000 { values += [(5, 1, 1, [h < 0 ? 1 : 0]), (6, 5, 1, n(Int((abs(h) * 100).rounded()), 4) + n(100, 4))] }
        values += [(7, 5, 3, [c.hour!, c.minute!, c.second!].flatMap { n($0, 4) + n(1, 4) }), (0x12, 2, datum.count, datum), (0x1D, 2, day.count, day)]
        var far = place + 6 + 12 * values.count, tail: [UInt8] = []
        out += n(values.count, 2)
        for v in values {
            if v.bytes.count <= 4 { out += line(v.tag, v.kind, v.count, v.bytes); continue }
            out += line(v.tag, v.kind, v.count, n(far, 4))
            tail += v.bytes + (v.bytes.count % 2 == 0 ? [] : [0])
            far = place + 6 + 12 * values.count + tail.count
        }
        return out + n(0, 4) + tail
    }

    /// First what goes in the empty room, which nobody reads yet; then, the four bytes that send there. If the photo does not say then
    /// where it was taken, everything goes back.
    static func write(_ p: Track.Point, in photo: URL, _ r: Room, reads: (URL) -> (latitude: Double, longitude: Double)? = location) -> Bool {
        let new = bytes(p, r), at = UInt64(r.notes + r.free.lowerBound), start = UInt64(r.notes + 4)
        guard new.count <= r.free.count, let f = try? FileHandle(forUpdating: photo) else { return false }
        defer { try? f.close() }
        func pointer(_ v: Int) -> Data { let b = (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }; return Data(r.little ? b : b.reversed()) }
        let dated = (try? FileManager.default.attributesOfItem(atPath: photo.path))?[.modificationDate], before = FileCheck.taken(photo)?.moment
        do {
            try f.seek(toOffset: at)
            guard let old = try f.read(upToCount: new.count), old.count == new.count else { return false }
            func put(_ d: Data, _ o: UInt64) throws { try f.seek(toOffset: o); try f.write(contentsOf: d); try f.synchronize() }
            try put(Data(new), at)
            try put(pointer(r.free.lowerBound), start)
            let now = reads(photo)
            let well = now.map { abs($0.latitude - p.latitude) < 1e-5 && abs($0.longitude - p.longitude) < 1e-5 } ?? false
            if !well || FileCheck.taken(photo)?.moment != before {
                try put(pointer(r.first), start)
                try put(old, at)
            }
            if let dated { try? FileManager.default.setAttributes([.modificationDate: dated], ofItemAtPath: photo.path) }
            return well
        } catch { return false }
    }

    static func xmp(_ p: Track.Point) -> String {
        func angle(_ v: Double, _ plus: String, _ minus: String) -> String {
            let m = (abs(v) * 60 * 1_000_000).rounded() / 1_000_000, whole = Int(m / 60)
            return String(format: "%d,%.6f%@", locale: Locale(identifier: "en_US_POSIX"), whole, m - Double(whole) * 60, v < 0 ? minus : plus)
        }
        let h = p.height.map { "\n    exif:GPSAltitude=\"\(Int((abs($0) * 100).rounded()))/100\"\n    exif:GPSAltitudeRef=\"\($0 < 0 ? 1 : 0)\"" } ?? ""
        return """
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:exif="http://ns.adobe.com/exif/1.0/"
            exif:GPSVersionID="2.3.0.0"
            exif:GPSMapDatum="WGS-84"
            exif:GPSLatitude="\(angle(p.latitude, "N", "S"))"
            exif:GPSLongitude="\(angle(p.longitude, "E", "W"))"\(h)
            exif:GPSTimeStamp="\(ISO8601DateFormatter().string(from: p.time))"/>
         </rdf:RDF>
        </x:xmpmeta>

        """
    }
}
