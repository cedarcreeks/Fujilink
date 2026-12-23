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

/// Copies files from the camera into a folder, one folder per day. It never replaces a file.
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

    /// Where the file goes: its copy if it is already there (same day, name and length), or the first free name.
    public func place(_ item: Item) -> (url: URL, exists: Bool) {
        let dir = folder.appendingPathComponent(Self.day(item.taken))
        for n in 1... {
            let u = dir.appendingPathComponent(Self.name(item.name, n))
            guard let a = try? FileManager.default.attributesOfItem(atPath: u.path) else { return (u, false) }
            if let size = item.size, (a[.size] as? NSNumber)?.uint64Value == UInt64(size) { return (u, true) }
        }
        fatalError("unreachable")
    }

    /// Whether a file seen at a glance, without its length, is already there: same day, name and moment, and as many pixels
    /// (one that the camera reduced is not the photo). When in doubt, no: before copying, `copy` looks at the length.
    public func has(_ item: Item) -> Bool {
        if item.size != nil { return place(item).exists }
        guard let taken = item.taken else { return false }
        let dir = folder.appendingPathComponent(Self.day(taken))
        for n in 1... {
            let u = dir.appendingPathComponent(Self.name(item.name, n))
            guard let a = try? FileManager.default.attributesOfItem(atPath: u.path) else { return false }
            guard let when = a[.modificationDate] as? Date, abs(when.timeIntervalSince(taken)) < 1 else { continue }
            guard ["jpg", "jpeg"].contains(u.pathExtension.lowercased()) else { return true }
            if let p = FileCheck.pixels(u), max(p.width, p.height) >= Int(max(item.pixels.width, item.pixels.height)) { return true }
        }
        fatalError("unreachable")
    }

    /// The name of the file, or of its n-th namesake.
    private static func name(_ s: String, _ n: Int) -> String {
        let (stem, ext) = ((s as NSString).deletingPathExtension, (s as NSString).pathExtension)
        return n == 1 ? s : "\(stem) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")
    }

    public func copy(_ handle: UInt32, from session: CameraSession, progress: (Int, Int) -> Void = { _, _ in }) throws -> Outcome {
        try copy(session.info(handle), from: session, progress: progress)
    }

    /// `item`, with its real length: what `CameraSession.info` has just said.
    public func copy(_ item: Item, from session: CameraSession, progress: (Int, Int) -> Void = { _, _ in }) throws -> Outcome {
        let (url, exists) = place(item)
        if exists {
            session.log.write("\(item.name): already in the folder")
            return .alreadyThere(url)
        }
        let dir = url.deletingLastPathComponent()
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch { throw CopyError.disk(error.localizedDescription) }
        if let free = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free > 0, free < Int64(item.size ?? 0) + 50_000_000 { throw CopyError.noRoom(item.name) }
        // Under another name until it is whole: a cut leaves no half photo that looks like a photo.
        let part = dir.appendingPathComponent(".\(url.lastPathComponent).fujilink-part")
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: nil), let f = try? FileHandle(forWritingTo: part) else {
            throw CopyError.disk(dir.path)
        }
        do {
            try session.read(item, progress: progress) { piece in
                do { try f.write(contentsOf: piece) } catch { throw CopyError.disk(error.localizedDescription) }
            }
            do { try f.synchronize(); try f.close() } catch { throw CopyError.disk(error.localizedDescription) }
            if let why = FileCheck.problem(part, named: item.name) { throw CopyError.damaged(item.name, why) }
            if let d = item.taken { try? FileManager.default.setAttributes([.creationDate: d, .modificationDate: d], ofItemAtPath: part.path) }
            // fails instead of replacing if someone has put a file there meanwhile
            guard renamex_np(part.path, url.path, UInt32(RENAME_EXCL)) == 0 else { throw CopyError.disk(String(cString: strerror(errno))) }
        } catch {
            try? f.close()
            try? FileManager.default.removeItem(at: part)
            session.log.write("\(item.name): \(error)")
            throw error
        }
        let reduced = FileCheck.pixels(url).map { max($0.width, $0.height) < Int(max(item.pixels.width, item.pixels.height)) } ?? false
        session.log.write("\(item.name): copied, \(item.size ?? 0) bytes\(reduced ? ", REDUCED by the camera" : "")")
        return .copied(url, reduced: reduced)
    }
}
