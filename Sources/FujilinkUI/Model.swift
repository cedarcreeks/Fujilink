import AppKit
import Combine
import FujilinkKit

/// What the window shows and does. The camera's conversation runs in its own thread, one thing at a time.
@MainActor
public final class LinkModel: ObservableObject {
    public enum Phase: Equatable { case idle, opening(CameraSession.Step), ready, copying, closing }
    public struct Row: Identifiable, Equatable {
        public let id: UInt32
        /// Nil until the camera has told of it; without its length until it is copied.
        public var item: Item?
        public var thumbnail: NSImage?
        public var already = false
    }

    /// Says so in the window: what is seen is not the person's camera.
    public var simulated = false
    @Published public private(set) var phase = Phase.idle
    @Published public private(set) var camera = ""
    @Published public private(set) var rows: [Row] = []
    @Published public var selection: Set<UInt32> = []
    /// What went wrong, or what came of the last copy.
    @Published public private(set) var problem: String?
    @Published public private(set) var result: [String] = []
    @Published public private(set) var copying = (index: 0, of: 0, name: "", fraction: 0.0)
    @Published public private(set) var mayBeOnCamera = false
    @Published public var folder: URL { didSet { if keepsSettings { Self.keep(folder) }; markAlready() } }

    /// Tests leave the person's folder as it was.
    public var keepsSettings = true
    /// Told of each photo that arrives: what an app that hosts the window does with them.
    public var onCopied: ((URL) -> Void)?
    public var settings = CameraSession.Settings()
    /// Nil keeps the log only in memory.
    public var logFolder: URL? = SessionLog.defaultFolder
    public private(set) var log: SessionLog?

    private var session: CameraSession?
    private let queue = DispatchQueue(label: "Fujilink.camera", qos: .userInitiated)
    private var filler: Task<Void, Never>?
    /// The place of each file in `rows`, and the first one that may be still to be asked for.
    private var places: [UInt32: Int] = [:]
    private var firstToAsk = 0
    /// What is on the screen goes first.
    private var onScreen: Set<UInt32> = []

    public init() {
        folder = Self.kept() ?? URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/Fujilink")
    }

    // The app lives in macOS's sandbox: of the person's folders it only reaches Pictures and the one they choose, and to reach
    // that one again next time it needs the permission that macOS gives with it, not just its name.
    private static let nameKey = "FujilinkFolder", permissionKey = "FujilinkFolderPermission"
    private static func keep(_ u: URL) {
        UserDefaults.standard.set(u.path, forKey: nameKey)
        UserDefaults.standard.set(try? u.bookmarkData(options: .withSecurityScope), forKey: permissionKey)
    }
    private static func kept() -> URL? {
        var old = false
        if let d = UserDefaults.standard.data(forKey: permissionKey),
           let u = try? URL(resolvingBookmarkData: d, options: .withSecurityScope, bookmarkDataIsStale: &old), u.startAccessingSecurityScopedResource() {
            if old { keep(u) }
            return u
        }
        return UserDefaults.standard.string(forKey: nameKey).map { URL(fileURLWithPath: $0) }
    }

    public var busy: Bool { ![.idle, .ready].contains(phase) }
    /// All of the card is in the list.
    public var listed: Bool { told == rows.count }
    private var onTheCard = 0
    /// How many files the camera counts and does not give: over Wi-Fi an X-T30 II says «access denied» about its RAF files.
    public var kept: Int { max(0, onTheCard - rows.count) }
    /// How many files the camera has told of.
    public var told: Int { rows.reduce(0) { $0 + ($1.item == nil ? 0 : 1) } }
    /// What can be seen and is not on the Mac.
    public var newOnes: [UInt32] { shown.filter { !$0.already }.map(\.id) }

    /// The kinds of file that the person has hidden.
    @Published public private(set) var hidden: Set<Item.Kind> = []
    /// What is seen: everything but the hidden kinds. A file the camera has not told of yet keeps its place until it is known.
    public var shown: [Row] { hidden.isEmpty ? rows : rows.filter { $0.item.map { !hidden.contains($0.kind) } ?? true } }
    public func count(_ k: Item.Kind) -> Int { rows.reduce(0) { $0 + ($1.item?.kind == k ? 1 : 0) } }
    /// What is hidden is not chosen either: nothing is copied without being seen.
    public func show(_ k: Item.Kind, _ on: Bool) {
        if on { hidden.remove(k) } else {
            hidden.insert(k)
            selection.subtract(rows.filter { $0.item?.kind == k }.map(\.id))
        }
    }
    /// With a kind hidden, not until the whole card is known: it would choose files of that kind.
    public var canChooseAll: Bool { hidden.isEmpty || listed }
    public func chooseAll() { if canChooseAll { selection = Set(shown.map(\.id)) } }

    public func lookAtNetwork() { let m = Network.mayBeOnCamera; if m != mayBeOnCamera { mayBeOnCamera = m } }

    /// Runs a piece of the conversation in the camera's thread and comes back with its result.
    private func ask<T>(_ s: CameraSession, _ body: @escaping (CameraSession) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try body(s) }) } }
    }

    // MARK: Connecting

    public func connect() async {
        guard phase == .idle else { return }
        (problem, result, rows, selection, copying) = (nil, [], [], [], (0, 0, "", 0))
        (places, firstToAsk, onScreen) = ([:], 0, [])
        let log = SessionLog(folder: logFolder), s = CameraSession(settings: settings, log: log)
        (self.log, session, phase) = (log, s, .opening(.connecting))
        do {
            let (name, handles, all) = try await ask(s) { s in
                try s.open { step in DispatchQueue.main.async { if case .opening = self.phase { self.phase = .opening(step) } } }
                return (s.cameraName, s.handles, s.onTheCard)
            }
            (camera, rows, phase, onTheCard) = (name, handles.map { Row(id: $0) }, .ready, all)
            number()
            filler = Task { await fill(s) }
        } catch { await end(error) }
    }

    private func number() { places = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) }) }

    /// While nothing else is asked of the camera: what is on the screen, then the rest, newest first. With nothing left, a word
    /// now and then: the camera hangs up on whoever says nothing.
    private func fill(_ s: CameraSession) async {
        var quiet = Date(), summed = false
        while !Task.isCancelled, session === s {
            guard phase == .ready else { try? await Task.sleep(for: .milliseconds(50)); continue }
            do {
                if let h = next() {
                    try await glance(h, s)
                } else if !summed {
                    summed = true
                    let kinds = Dictionary(grouping: rows.compactMap(\.item)) { ($0.name as NSString).pathExtension.uppercased() }
                    s.log.write("on the card: " + kinds.map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", ")
                        + "; upright: \(rows.filter { [6, 8].contains($0.item?.orientation) }.count)")
                } else if quiet.timeIntervalSinceNow < -3 {
                    try await ask(s) { try $0.stillHere() }
                } else {
                    try? await Task.sleep(for: .milliseconds(200))
                    continue
                }
                quiet = Date()
            } catch {
                if session === s, phase == .ready { await end(error) }
                return
            }
        }
    }

    private func next() -> UInt32? {
        // from the top of the screen down
        if let i = onScreen.compactMap({ places[$0] }).filter({ rows[$0].item == nil }).min() { return rows[i].id }
        while firstToAsk < rows.count, rows[firstToAsk].item != nil { firstToAsk += 1 }
        return firstToAsk < rows.count ? rows[firstToAsk].id : nil
    }

    private func glance(_ h: UInt32, _ s: CameraSession) async throws {
        let g = try await ask(s) { s -> (item: Item, thumbnail: Data?)? in
            // a file the camera cannot describe is left out; the others go on
            do { return try s.glance(h) } catch let e as LinkError where !e.endsTheConnection { return nil }
        }
        guard let i = places[h] else { return }
        guard let g else {
            rows.remove(at: i)
            selection.remove(h)
            firstToAsk = min(firstToAsk, i)
            return number()
        }
        var r = rows[i]
        (r.item, r.thumbnail, r.already) = (g.item, g.thumbnail.flatMap { Miniature.upright($0, of: g.item) }.map { NSImage(cgImage: $0, size: .zero) }, r.already || Copier(folder: folder).has(g.item))
        rows[i] = r
    }

    /// A cell has come onto the screen, or has left it.
    public func seen(_ h: UInt32) { onScreen.insert(h) }
    public func gone(_ h: UInt32) { onScreen.remove(h) }

    private func markAlready() { for i in rows.indices { rows[i].already = rows[i].item.map(Copier(folder: folder).has) ?? false } }

    // MARK: Copying

    public func copy(_ handles: [UInt32]) async {
        guard phase == .ready, let s = session, !handles.isEmpty else { return }
        (phase, problem, result) = (.copying, nil, [])
        let copier = Copier(folder: folder)
        var copied: [URL] = [], there = 0, reduced = 0, failed: [String] = []
        for (k, h) in handles.enumerated() {
            guard let i = places[h] else { continue }
            copying = (k + 1, handles.count, rows[i].item?.name ?? "", 0)
            do {
                let o = try await ask(s) { s -> Copier.Outcome in
                    let item = try s.info(h)
                    DispatchQueue.main.async { if self.copying.index == k + 1 { self.copying.name = item.name } }
                    return try copier.copy(item, from: s) { done, size in
                        let f = Double(done) / Double(size)
                        DispatchQueue.main.async { if self.copying.index == k + 1 { self.copying.fraction = f } }
                    }
                }
                switch o {
                case let .copied(u, small):
                    copied.append(u)
                    if small { reduced += 1 }
                    onCopied?(u)
                case .alreadyThere: there += 1
                }
                rows[i].already = true
                selection.remove(h)
            } catch let e as CopyError {
                failed.append(Tx.say(e))
                if case .damaged = e { continue }  // the next one may be fine; without room or disk, none will
                break
            } catch {
                report(copied.count, there, reduced, failed)
                return await end(error)
            }
        }
        report(copied.count, there, reduced, failed)
        phase = .ready
    }

    private func report(_ copied: Int, _ there: Int, _ reduced: Int, _ failed: [String]) {
        result = copied + there > 0 ? [String(format: Tx.t("done"), copied, there)] : []
        if reduced > 0 { result.append(String(format: Tx.t("reduced"), reduced)) }
        if !failed.isEmpty { result.append(String(format: Tx.t("failed"), failed.count)); result += failed.prefix(3) }
    }

    // MARK: Leaving

    public func stop() { session?.stop.raise() }

    public func disconnect() async {
        guard phase == .ready else { return }
        await end(nil)
    }

    private func end(_ error: Error?) async {
        filler?.cancel()
        phase = .closing
        if let s = session { _ = try? await ask(s) { $0.close() } }
        session = nil
        if let error { problem = Tx.say(error); log?.write("shown: \(error)") }
        // what was on the card is still listed after a cut, but nothing can be asked for
        phase = .idle
    }

    /// When the app is closed: stops what is under way and says goodbye, for three seconds at most.
    public func closeNow() {
        guard let s = session else { return }
        s.stop.raise()
        let done = DispatchSemaphore(value: 0)
        queue.async { s.close(); done.signal() }
        _ = done.wait(timeout: .now() + 4)
        session = nil
    }
}
