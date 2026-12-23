import AppKit
import Combine
import FujilinkKit

/// What the window shows and does. The camera's conversation runs in its own thread, one thing at a time.
@MainActor
public final class LinkModel: ObservableObject {
    public enum Phase: Equatable { case idle, opening(CameraSession.Step), ready, copying, closing }
    public struct Row: Identifiable, Equatable {
        public let item: Item
        public var thumbnail: NSImage?
        /// The camera has no miniature of it, or it has been asked for.
        var asked = false
        public var already: Bool
        public var id: UInt32 { item.handle }
    }

    /// Says so in the window: what is seen is not the person's camera.
    public var simulated = false
    @Published public private(set) var phase = Phase.idle
    @Published public private(set) var camera = ""
    @Published public private(set) var rows: [Row] = []
    @Published public private(set) var total = 0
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
    private var pending: ArraySlice<UInt32> = []
    /// What is on the screen without its miniature: it goes first.
    private var visible: [UInt32] = []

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
    public var listed: Bool { rows.count == total }
    public var newOnes: [UInt32] { rows.filter { !$0.already }.map(\.id) }

    public func lookAtNetwork() { let m = Network.mayBeOnCamera; if m != mayBeOnCamera { mayBeOnCamera = m } }

    /// Runs a piece of the conversation in the camera's thread and comes back with its result.
    private func ask<T>(_ s: CameraSession, _ body: @escaping (CameraSession) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try body(s) }) } }
    }

    // MARK: Connecting

    public func connect() async {
        guard phase == .idle else { return }
        (problem, result, rows, selection, total, copying) = (nil, [], [], [], 0, (0, 0, "", 0))
        let log = SessionLog(folder: logFolder), s = CameraSession(settings: settings, log: log)
        (self.log, session, phase) = (log, s, .opening(.connecting))
        do {
            let (name, handles) = try await ask(s) { s in
                try s.open { step in DispatchQueue.main.async { if case .opening = self.phase { self.phase = .opening(step) } } }
                return (s.cameraName, s.handles)
            }
            (camera, total, pending, visible, phase) = (name, handles.count, handles[...], [], .ready)
            filler = Task { await fill(s) }
        } catch { await end(error) }
    }

    /// While nothing else is asked of the camera: the miniatures on the screen, then the rest of the list, newest first, then
    /// the other miniatures. With nothing left, a word now and then: the camera hangs up on whoever says nothing.
    private func fill(_ s: CameraSession) async {
        var quiet = Date()
        while !Task.isCancelled, session === s {
            guard phase == .ready else { try? await Task.sleep(for: .milliseconds(50)); continue }
            do {
                if let h = nextOnScreen() {
                    try await miniature(h, s)
                } else if let h = pending.first {
                    pending.removeFirst()
                    guard let item = try await ask(s, { s in
                        // a file the camera cannot describe is left out; the others go on
                        do { return try s.info(h) } catch let e as LinkError where !e.endsTheConnection { return nil }
                    }) else { total -= 1; continue }
                    rows.append(Row(item: item, already: Copier(folder: folder).place(item).exists))
                } else if let r = rows.first(where: { !$0.asked }) {
                    try await miniature(r.id, s)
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

    private func nextOnScreen() -> UInt32? {
        while let h = visible.popLast() { if rows.contains(where: { $0.id == h && !$0.asked }) { return h } }
        return nil
    }

    private func miniature(_ h: UInt32, _ s: CameraSession) async throws {
        let d = try await ask(s) { try $0.thumbnail(h) }
        guard let i = rows.firstIndex(where: { $0.id == h }) else { return }
        rows[i].asked = true
        rows[i].thumbnail = d.flatMap { NSImage(data: $0) }
    }

    /// A cell has come onto the screen.
    public func seen(_ h: UInt32) { if visible.count > 300 { visible.removeFirst(150) }; visible.append(h) }

    private func markAlready() { for i in rows.indices { rows[i].already = Copier(folder: folder).place(rows[i].item).exists } }

    // MARK: Copying

    public func copy(_ handles: [UInt32]) async {
        guard phase == .ready, let s = session, !handles.isEmpty else { return }
        (phase, problem, result) = (.copying, nil, [])
        let copier = Copier(folder: folder)
        var copied: [URL] = [], there = 0, reduced = 0, failed: [String] = []
        for (k, h) in handles.enumerated() {
            guard let i = rows.firstIndex(where: { $0.id == h }) else { continue }
            copying = (k + 1, handles.count, rows[i].item.name, 0)
            do {
                let o = try await ask(s) { s in
                    try copier.copy(h, from: s) { done, size in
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
