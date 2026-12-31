// What a camera told of its card the last time, kept on the Mac: over Wi-Fi it tells of one file at a time, an X-T30 II took 111
// seconds for 873 (31-12-2026), and until then nobody knows which of them are films. Names, dates and sizes in pixels; no pictures.
import Foundation

public struct CardMemory: Codable, Equatable, Sendable {
    struct File: Codable, Equatable, Sendable {
        var name: String, taken: Date?, width: UInt32, height: UInt32, orientation: Int
    }
    var camera: String
    /// In the camera's order, newest first; nil where it had not told, or would not.
    var files: [File?]

    public init(camera: String, items: [Item?]) {
        self.camera = camera
        files = items.map { i in i.map { File(name: $0.name, taken: $0.taken, width: $0.pixels.width, height: $0.pixels.height, orientation: $0.orientation) } }
    }

    /// The file at this place, with the number that it has today.
    public func item(_ place: Int, handle: UInt32) -> Item? {
        guard files.indices.contains(place), let f = files[place] else { return nil }
        return Item(handle: handle, remembered: f)
    }
    public var count: Int { files.count }
    public var known: Int { files.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
    public func isOf(_ camera: String) -> Bool { self.camera == camera }

    /// Among the caches, which macOS may empty when it needs the room: only the last card.
    public static var defaultFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Fujilink/last-card.json")
    }
    public init?(from file: URL) {
        guard let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode(CardMemory.self, from: d) else { return nil }
        self = m
    }
    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
