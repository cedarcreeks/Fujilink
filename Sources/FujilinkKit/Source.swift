import Foundation

/// Where the photos are: a camera, over its Wi-Fi (`CameraSession`), or a camera or a card connected to the Mac (`CardSession`).
/// All that can be asked of either is here, and all of it is reading. It blocks the thread that calls it and takes one call at a
/// time; only `stop` may be used meanwhile, from any thread.
public protocol PhotoSource: AnyObject, Sendable {
    var log: SessionLog { get }
    var stop: Stop { get }
    var cameraName: String { get }
    /// Newest first.
    var handles: [UInt32] { get }
    /// How many files it says that there are, also those that it does not give.
    var onTheCard: Int { get }
    func open(progress: (CameraSession.Step) -> Void) throws
    /// What is known of a file without asking for it: everything on a card, nothing over Wi-Fi.
    func known(_ handle: UInt32) -> Item?
    func info(_ handle: UInt32, realSize: Bool) throws -> Item
    func glance(_ handle: UInt32) throws -> (item: Item, thumbnail: Data?)
    /// `had`: the bytes that arrived before a cut, and the last ones of them, up to 511.
    func read(_ wanted: Item, after had: (count: Int, tail: [UInt8]), progress: (Int, Int) -> Void, write: (Data) throws -> Void) throws
    func stillHere() throws
    func close()
}

extension CameraSession: PhotoSource {
    public func known(_ handle: UInt32) -> Item? { nil }
}

/// A file on a card, as the card's list says.
struct CardFile: Equatable, Sendable {
    var name: String, size: Int, date: Date?, pixels: (width: UInt32, height: UInt32)
    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.size == b.size && a.date == b.date && a.pixels == b.pixels }
}

/// What is asked of a camera or a card connected to the Mac. There is no word here for writing, renaming or deleting. Each call
/// waits for its answer, and throws `LinkError.unplugged` if there is nobody to give it any more.
protocol CardDevice: AnyObject, Sendable {
    var name: String { get }
    /// `progress`: of a hundred, now and then.
    func list(_ stop: Stop, progress: (Int) -> Void) throws -> [CardFile]
    /// A small image, with how the camera was held in EXIF's numbers.
    func thumbnail(_ n: Int, _ stop: Stop) throws -> (data: Data?, orientation: Int)
    func bytes(_ n: Int, from: Int, count: Int, _ stop: Stop) throws -> Data
    func isThere() -> Bool
    func close()
}

/// The photos of a card, or of a camera connected by cable as a card reader. This is how the RAF files come from the cameras that
/// keep them over Wi-Fi.
public final class CardSession: PhotoSource, @unchecked Sendable {
    public let log: SessionLog
    public let stop = Stop()
    public var cameraName: String { device.name }
    public private(set) var handles: [UInt32] = []
    public var onTheCard: Int { handles.count }
    private let device: CardDevice
    /// In the order of `handles`, which are their places from 1; and where each one is in the device's list.
    private var items: [Item] = [], places: [Int] = []
    /// A USB 2 cable takes a tenth of a second for this much.
    static let piece = 4 << 20

    init(_ device: CardDevice, log: SessionLog) { (self.device, self.log) = (device, log) }

    /// The kinds that these cameras make: the rest of a card is not shown, nor what macOS leaves beside the files («._DSCF0001.RAF»).
    static let kinds: Set<String> = ["JPG", "JPEG", "RAF", "HIF", "HEIF", "HEIC", "MOV", "MP4", "AVI"]

    public func open(progress: (CameraSession.Step) -> Void) throws {
        progress(.openingGallery)
        do {
            let all = try device.list(stop) { progress(.listing($0)) }
            func stem(_ n: Int) -> String { (all[n].name as NSString).deletingPathExtension }
            places = all.indices.filter { all[$0].size > 0 && !all[$0].name.hasPrefix(".") && Self.kinds.contains((all[$0].name as NSString).pathExtension.uppercased()) }
                .sorted { a, b in
                    let (x, y) = (all[a].date ?? .distantPast, all[b].date ?? .distantPast)
                    // of the same second, the last number first; of the same shot, the JPEG before the RAF
                    return x != y ? x > y : stem(a) != stem(b) ? stem(a) > stem(b) : all[a].name < all[b].name
                }
            handles = places.indices.map { UInt32($0 + 1) }
            items = zip(handles, places).map { Item(handle: $0, file: all[$1]) }
            let shown = Set(places), rest = all.indices.filter { !shown.contains($0) }
            let kinds = Dictionary(grouping: rest) { (all[$0].size > 0 ? "" : "empty ") + String((all[$0].name as NSString).pathExtension.uppercased().prefix(5)) }
            log.write("connected to the Mac: \(items.count) files, and \(rest.count) of other kinds or empty"
                + (rest.isEmpty ? "" : ": " + kinds.map { "\($0.value.count) «\($0.key)»" }.sorted().prefix(10).joined(separator: ", ")))
            progress(.ready)
        } catch {
            close()
            throw error
        }
    }

    public func known(_ handle: UInt32) -> Item? { items.indices.contains(Int(handle) - 1) ? items[Int(handle) - 1] : nil }

    public func info(_ handle: UInt32, realSize: Bool = true) throws -> Item {
        guard let i = known(handle) else { throw LinkError.answered(0x2009, "there is no file \(handle)") }
        return i
    }

    public func glance(_ handle: UInt32) throws -> (item: Item, thumbnail: Data?) {
        let i = try info(handle), n = places[Int(handle) - 1], inside = try look(i, n)
        let t = try inside?.miniature.map { ($0, inside?.orientation ?? 1) } ?? device.thumbnail(n, stop)
        items[Int(handle) - 1] = i.held(t.orientation, inside)
        return (items[Int(handle) - 1], t.data.flatMap { FileCheck.isSmall($0) ? $0 : nil })
    }

    public func read(_ wanted: Item, after had: (count: Int, tail: [UInt8]) = (0, []), progress: (Int, Int) -> Void = { _, _ in }, write: (Data) throws -> Void) throws {
        let item = try info(wanted.handle), n = places[Int(wanted.handle) - 1], size = item.size ?? 0
        guard item.isSame(as: wanted), had.count <= size, had.tail.count == min(511, had.count) else { throw LinkError.garbled("\(item.name) is not the one there was") }
        if !had.tail.isEmpty {
            guard try [UInt8](device.bytes(n, from: had.count - had.tail.count, count: had.tail.count, stop)) == had.tail else { throw LinkError.garbled("\(item.name) changed while it was being read") }
        }
        var done = had.count
        while done < size {
            if stop.isSet { throw LinkError.cancelled }
            let want = min(Self.piece, size - done), b = try device.bytes(n, from: done, count: want, stop)
            guard !b.isEmpty, b.count <= want else { throw CopyError.damaged(item.name, "it stops at \(done) of \(size) bytes") }
            try write(b)
            done += b.count
            progress(done, size)
        }
    }

    /// The RAF files and the films, inside; nil if there is nothing to see there or it cannot be read.
    private func look(_ i: Item, _ n: Int) throws -> Inside? {
        guard i.kind == .raw || i.kind == .film else { return nil }
        let p = Inside.Pages(size: i.size ?? 0) { [device, stop] in try device.bytes(n, from: $0, count: $1, stop) }
        do { return try i.kind == .raw ? Inside.raf(p) : Inside.film(p) } catch is CopyError { return nil }
    }

    public func stillHere() throws { if !device.isThere() { throw LinkError.unplugged } }

    public func close() {
        stop.lower()
        device.close()
    }
}
