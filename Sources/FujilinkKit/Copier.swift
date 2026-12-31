import Darwin
import Foundation
import ImageIO

public enum CopyError: Error, Equatable, CustomStringConvertible, Sendable {
    case damaged(String, String)
    case noRoom(String)
    case disk(String)

    public var description: String {
        switch self {
        case let .damaged(n, why): return "\(n) arrived damaged (\(why)); the copy was discarded and the original is still in the camera"
        case let .noRoom(n): return "there is no room for \(n)"
        case let .disk(s): return "it could not be written: \(s)"
        }
    }
}

/// Whether a file that has just arrived is whole, judged by its own contents.
public enum FileCheck {
    /// What is wrong with it, or nil. Kinds that are not known are only judged by their length, which the session checks.
    public static func problem(_ url: URL, named name: String) -> String? {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return jpeg(url)
        case "raf": return raf(url)
        case "mov", "mp4": return atoms(url)
        default: return nil
        }
    }

    /// Beyond any camera's: a file that says it is larger is not opened, because opening it would take all the memory.
    static let mostPixels = 300_000_000
    private static func size(_ s: CGImageSource) -> (width: Int, height: Int)? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    /// Whether some bytes are a miniature that can be opened without a second thought.
    static func isSmall(_ d: Data) -> Bool {
        guard d.count >= 100, let s = CGImageSourceCreateWithData(d as CFData, nil), let p = size(s) else { return false }
        return p.width <= 2048 && p.height <= 2048
    }

    static func jpeg(_ url: URL) -> String? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(s) > 0, let p = size(s), p.width > 0, p.height > 0
        else { return "it does not open as a photo" }
        guard p.width <= mostPixels / p.height else { return "it says it is larger than any photo" }
        guard CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil
        else { return "it does not open as a photo" }
        guard CGImageSourceGetStatusAtIndex(s, 0) == .statusComplete else { return "the photo is cut short" }
        // ImageIO fills a photo that ends early with grey and calls it complete: the end mark has to be there.
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { return "it cannot be read" }
        var i = d.count - 1
        while i > 0, d[i] == 0 { i -= 1 }
        return i > 0 && d[i] == 0xD9 && d[i - 1] == 0xFF ? nil : "the photo has no end"
    }

    /// How the camera was held, as the file itself says; 1 if it says nothing.
    static func orientation(_ url: URL) -> Int {
        let p = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        return p?[kCGImagePropertyOrientation] as? Int ?? 1
    }

    /// What a photo says of itself. macOS does not open the RAF files of every camera, and then it is their preview, a JPEG, that says it.
    static func notes(_ url: URL) -> [CFString: Any]? {
        let p = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        guard p?[kCGImagePropertyExifDictionary] == nil, raf(url) == nil, let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { return p }
        func be(_ i: Int) -> Int { d[i..<i + 4].reduce(0) { $0 << 8 | Int($1) } }
        let preview = Data(d[be(0x54)..<be(0x54) + be(0x58)])
        return CGImageSourceCreateWithData(preview as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
    }

    /// When a photo says that it was taken: the time on the camera's clock, written as if it were UTC, and the moment it was,
    /// with the time zone that the photo gives or, without one, this Mac's. Nil if it is not a photo or says nothing.
    static func taken(_ url: URL) -> (wall: Date, moment: Date)? {
        guard let p = notes(url), let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let at = e[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let here = f.date(from: at) else { return nil }
        f.timeZone = TimeZone(identifier: "UTC")
        guard let wall = f.date(from: at) else { return nil }
        f.dateFormat = "yyyy:MM:dd HH:mm:ssXXXXX"
        return (wall, (e[kCGImagePropertyExifOffsetTimeOriginal] as? String).flatMap { f.date(from: at + $0) } ?? here)
    }

    /// Width and height in pixels of a JPEG.
    static func pixels(_ url: URL) -> (width: Int, height: Int)? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(size)
    }

    /// Fujifilm's RAW: a header that says where the preview, the notes and the sensor's data are; all must fit in the file.
    static func raf(_ url: URL) -> String? {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 0x6C else { return "it is too short" }
        guard d.prefix(15).elementsEqual("FUJIFILMCCD-RAW".utf8) else { return "it is not a RAF" }
        func be(_ i: Int) -> Int { d[i..<i + 4].reduce(0) { $0 << 8 | Int($1) } }
        for (what, at) in [("preview", 0x54), ("notes", 0x5C), ("sensor data", 0x64)] {
            let (offset, length) = (be(at), be(at + 4))
            guard offset >= 0x6C, length > 1 else { return "its \(what) is missing" }
            guard offset + length <= d.count else { return "its \(what) is cut short" }
        }
        let preview = be(0x54)
        return d[preview] == 0xFF && d[preview + 1] == 0xD8 ? nil : "its preview is not a photo"
    }

    /// Films: a chain of boxes, each with its length, that has to end exactly where the file does.
    static func atoms(_ url: URL) -> String? {
        guard let f = try? FileHandle(forReadingFrom: url), let end = try? f.seekToEnd() else { return "it cannot be read" }
        defer { try? f.close() }
        var at: UInt64 = 0, seen: Set<String> = [], boxes = 0
        while at < end {
            boxes += 1
            guard boxes < 10_000 else { return "it is not a film" }
            guard (try? f.seek(toOffset: at)) != nil, let h = try? f.read(upToCount: 16), h.count >= 8 else { return "it is cut short" }
            var length = h.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            seen.insert(String(decoding: h[4..<8], as: UTF8.self))
            if length == 1 { guard h.count == 16 else { return "it is cut short" }; length = h[8..<16].reduce(0) { $0 << 8 | UInt64($1) } }
            if length == 0 { length = end - at }
            guard length >= 8, length <= end - at else { return "it is cut short" }
            at += length
        }
        return seen.contains("moov") && seen.contains("mdat") ? nil : "it is not a whole film"
    }
}

/// Copies files from the camera into a folder, all together. It never replaces a file.
public struct Copier {
    public enum Outcome: Equatable, Sendable {
        /// `reduced`: the camera sent a smaller copy instead of the photo.
        case copied(URL, reduced: Bool)
        case alreadyThere(URL)
    }
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    static func day(_ d: Date?) -> String {
        guard let d else { return "no date" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// The names a file can have in the folder: the camera's own; if another photo has it, with its date; and then numbered.
    private func names(_ item: Item) -> some Sequence<URL> {
        let (stem, ext) = ((item.name as NSString).deletingPathExtension, (item.name as NSString).pathExtension)
        return (0...).lazy.map { n in
            let mark = n == 0 ? "" : item.taken == nil ? " (\(n + 1))" : "_\(Self.day(item.taken))" + (n == 1 ? "" : " (\(n))")
            return folder.appendingPathComponent(stem + mark + (ext.isEmpty ? "" : ".\(ext)"))
        }
    }

    /// Its copy, if one of the files with its names is it, and otherwise the first free name. A camera's numbers start again
    /// every 9999 photos, so its name alone says nothing. The first name may be free and the photo be under the second.
    private func look(for item: Item, isIt: (URL) -> Bool) -> (url: URL, exists: Bool) {
        var free: URL?
        for (n, u) in names(item).enumerated() {
            if FileManager.default.fileExists(atPath: u.path) {
                if isIt(u) { return (u, true) }
            } else {
                free = free ?? u
                if n > 0 { break }
            }
        }
        return (free!, false)
    }

    /// Every copy keeps, in an attribute of its file, what the camera said of it: that tells two photos apart without guessing,
    /// and knows the one that has been edited since.
    private static let markName = "io.github.cedarcreeks.fujilink"
    private static func mark(_ item: Item) -> String { "\(item.name) \(item.taken.map { Int($0.timeIntervalSince1970) } ?? 0) \(item.size ?? 0)\(item.fromCard ? " card" : "")" }
    /// Two that came over Wi-Fi have the same second or are two photos. With a card, whose zone is not known, the moments are compared
    /// as those of any other file: name and length are the same already.
    private static func says(_ mark: String, _ item: Item) -> Bool {
        let w = mark.split(separator: " ")
        guard w.count == 3 || w.count == 4 && w[3] == "card", let seconds = Double(w[1]), w[0] == item.name, item.size.map({ w[2] == "\($0)" }) ?? true else { return false }
        guard let taken = item.taken, seconds != 0 else { return item.taken == nil && seconds == 0 }
        let noted = Date(timeIntervalSince1970: seconds)
        return item.fromCard || w.count == 4 ? sameTime(noted, taken) || sameFilm(noted, taken, item) : Int(taken.timeIntervalSince1970) == Int(seconds)
    }
    /// Whole quarters of an hour, up to a day, are taken for another time zone; and a card keeps only even seconds.
    static func sameTime(_ a: Date, _ b: Date) -> Bool {
        let apart = a.timeIntervalSince(b)
        return abs(apart) < 86_403 && abs(apart - (apart / 900).rounded() * 900) <= 2
    }
    /// Of a film the camera says over Wi-Fi when it began, and a card has when it ended (seen with an X-T30 II: 8 s apart, for one of 7 s).
    /// With the same name and exactly the same length, which are looked at apart, the same day is enough: a name comes back after 9,999.
    private static func sameFilm(_ a: Date, _ b: Date, _ item: Item) -> Bool { item.kind == .film && item.size != nil && abs(a.timeIntervalSince(b)) < 86_403 }
    /// Notes on a file what it is a copy of.
    static func note(_ u: URL, _ item: Item) {
        let b = Array(mark(item).utf8)
        _ = setxattr(u.path, markName, b, b.count, 0, 0)
    }
    static func isOurs(_ u: URL) -> Bool { mark(of: u) != nil }
    private static func mark(of u: URL) -> String? {
        var b = [UInt8](repeating: 0, count: 200)
        let n = getxattr(u.path, markName, &b, b.count, 0, 0)
        return n > 0 ? String(decoding: b.prefix(n), as: UTF8.self) : nil
    }

    /// Of a file without that mark, which came by another way: whether it was taken when the camera says. A photo is asked for
    /// the time it has inside, others for their file's.
    private static func sameMoment(_ u: URL, _ taken: Date, _ item: Item) -> Bool {
        let own = FileCheck.taken(u)?.wall ?? (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
        return own.map { sameTime($0, taken) || sameFilm($0, taken, item) } ?? false
    }

    /// Where the file goes: its copy if it is already there (same name, length and moment), or the first free name.
    public func place(_ item: Item) -> (url: URL, exists: Bool) {
        look(for: item) { u in
            if let m = Self.mark(of: u) { return Self.says(m, item) }
            let size = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? NSNumber
            return size?.intValue == item.size && item.taken.map { Self.sameMoment(u, $0, item) } ?? true
        }
    }

    /// Whether a file seen at a glance, without its length, is already there: same name and moment, and as many pixels (one
    /// that the camera reduced is not the photo). When in doubt, no: before copying, `copy` looks at the length.
    public func has(_ item: Item) -> Bool {
        if item.size != nil { return place(item).exists }
        guard let taken = item.taken else { return false }
        return look(for: item) { u in
            guard Self.mark(of: u).map({ Self.says($0, item) }) ?? Self.sameMoment(u, taken, item) else { return false }
            guard ["jpg", "jpeg"].contains(u.pathExtension.lowercased()) else { return true }
            return FileCheck.pixels(u).map { max($0.width, $0.height) >= Int(max(item.pixels.width, item.pixels.height)) } ?? false
        }.exists
    }

    public func copy(_ handle: UInt32, from session: any PhotoSource, progress: (Int, Int) -> Void = { _, _ in }) throws -> Outcome {
        try copy(session.info(handle, realSize: true), from: session, progress: progress)
    }

    /// Where a file is while it arrives. Under another name until it is whole: a cut leaves no half photo that looks like a photo.
    private static func part(of url: URL) -> URL { url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).fujilink-part") }

    /// Removes what had arrived of a file that will not be gone on with.
    public func forget(_ item: Item) { try? FileManager.default.removeItem(at: Self.part(of: place(item).url)) }

    /// `item`, with its real length: what `CameraSession.info` has just said. With `goesOn`, if the camera leaves in the middle,
    /// what had arrived stays, and the next call with the same file goes on from there; whoever does not call again, `forget`s it.
    public func copy(_ item: Item, from session: any PhotoSource, goesOn: Bool = false, progress: (Int, Int) -> Void = { _, _ in }) throws -> Outcome {
        let (url, exists) = place(item), t0 = Date()
        if exists {
            session.log.write("\(item.name): already in the folder")
            return .alreadyThere(url)
        }
        let dir = url.deletingLastPathComponent()
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch { throw CopyError.disk(error.localizedDescription) }
        if let free = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free > 0, free < Int64(item.size ?? 0) + 50_000_000 { throw CopyError.noRoom(item.name) }
        let part = Self.part(of: url), mark = Self.mark(item)
        let again = goesOn && Self.mark(of: part) == mark
        if !again {
            try? FileManager.default.removeItem(at: part)
            guard FileManager.default.createFile(atPath: part.path, contents: nil) else { throw CopyError.disk(dir.path) }
            Self.note(part, item)
        }
        guard let f = try? FileHandle(forUpdating: part) else { throw CopyError.disk(dir.path) }
        do {
            var had: (count: Int, tail: [UInt8]) = (0, [])
            do {
                had.count = Int(try f.seekToEnd())
                try f.seek(toOffset: UInt64(max(0, had.count - 511)))
                had.tail = [UInt8](try f.readToEnd() ?? Data())
            } catch { throw CopyError.disk(error.localizedDescription) }
            func receive() throws {
                try session.read(item, after: had, progress: progress) { piece in
                    do { try f.write(contentsOf: piece) } catch { throw CopyError.disk(error.localizedDescription) }
                }
            }
            if had.count > 0 { session.log.write("\(item.name): goes on from \(had.count)") }
            do { try receive() } catch LinkError.garbled where had.count > 0 {
                // what had arrived does not fit with what comes: from the beginning, once
                session.log.write("\(item.name): from the beginning")
                do { try f.truncate(atOffset: 0) } catch { throw CopyError.disk(error.localizedDescription) }
                had = (0, [])
                try receive()
            }
            do { try f.synchronize(); try f.close() } catch { throw CopyError.disk(error.localizedDescription) }
            if let why = FileCheck.problem(part, named: item.name) { throw CopyError.damaged(item.name, why) }
            if let d = FileCheck.taken(part)?.moment ?? item.taken { try? FileManager.default.setAttributes([.creationDate: d, .modificationDate: d], ofItemAtPath: part.path) }
            // fails instead of replacing if someone has put a file there meanwhile
            guard renamex_np(part.path, url.path, UInt32(RENAME_EXCL)) == 0 else { throw CopyError.disk(String(cString: strerror(errno))) }
        } catch {
            try? f.close()
            if !(goesOn && (error as? LinkError)?.mayPass == true) { try? FileManager.default.removeItem(at: part) }
            session.log.write("\(item.name): \(error)")
            throw error
        }
        let reduced = FileCheck.pixels(url).map { max($0.width, $0.height) < Int(max(item.pixels.width, item.pixels.height)) } ?? false
        session.log.write("\(item.name): copied\(url.lastPathComponent == item.name ? "" : " as \(url.lastPathComponent)"), \(item.size ?? 0) bytes in \(String(format: "%.1f", -t0.timeIntervalSinceNow)) s, orientation \(item.orientation) (its own: \(FileCheck.orientation(url)))\(reduced ? ", REDUCED by the camera" : "")")
        return .copied(url, reduced: reduced)
    }
}
