import AppKit
import Combine
import FujilinkKit

/// What the window shows and does. The camera's conversation runs in its own thread, one thing at a time.
@MainActor
public final class LinkModel: ObservableObject {
    public enum Phase: Equatable {
        case idle, opening(CameraSession.Step), ready, copying, closing
        /// The camera left by itself and is being waited for: what was chosen, and what was being copied, wait too.
        case returning(CameraSession.Step)
    }
    public struct Row: Identifiable, Equatable {
        public let id: UInt32
        /// Nil until the camera has told of it; without its length until it is copied.
        public var item: Item?
        public var thumbnail: NSImage?
        public var already = false
        /// It has been asked what there is to see of it. Of the files of a card everything else is known from the start.
        var asked = false
    }

    /// What the photos are being taken from: the Wi-Fi of a camera, something connected to the Mac, or a camera that sends them.
    public enum Route: Equatable { case wifi, cable(Connected), autoSave }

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
    @Published public private(set) var route = Route.wifi
    /// On the first page, the steps for a camera that sends its photos are open. (Here because `@State` needs Xcode.)
    @Published public var explainsSending = false
    /// The same, for cameras that turn their Wi-Fi on over Bluetooth.
    @Published public var explainsPairing = false
    public enum RadioState: Equatable { case quiet, working(Waker.Step), on(CameraNetwork) }
    @Published public private(set) var radio = RadioState.quiet
    /// The cameras that know this Mac.
    @Published public private(set) var paired: [Paired] = (UserDefaults.standard.data(forKey: LinkModel.pairedKey)).flatMap { try? JSONDecoder().decode([Paired].self, from: $0) } ?? []
    static let pairedKey = "FujilinkPaired"
    /// The Mac's Bluetooth, or one that is not there. It is only used once somebody asks for it: macOS asks them then.
    public var openRadio: (SessionLog) -> Waker = Waker.onThisMac
    private var waker: Waker?
    /// The cameras and cards connected to the Mac.
    @Published public private(set) var connected: [Connected] = []
    @Published public var folder: URL { didSet { if keepsSettings { Self.keep(folder) }; markAlready() } }

    /// Tests leave the person's folder as it was.
    public var keepsSettings = true
    /// Told of each photo that arrives: what an app that hosts the window does with them.
    public var onCopied: ((URL) -> Void)?
    public var settings = CameraSession.Settings()
    /// Nil keeps the log only in memory.
    public var logFolder: URL? = SessionLog.defaultFolder
    public private(set) var log: SessionLog?

    /// How long a camera that leaves is waited for (0: not at all), the wait before knocking again, which grows, and whether the
    /// Mac is on its network: without it there is nowhere to knock.
    public var patience: TimeInterval = 600, firstWait: TimeInterval = 1
    public var onNetwork: () -> Bool = { Network.mayBeOnCamera }
    /// The conversation with something connected to the Mac, or nil if it is not there.
    public var openCard: (Connected, SessionLog) -> PhotoSource?
    private let devices = ConnectedDevices()
    /// With nothing to ask, a word now and then: the camera hangs up on whoever says nothing, and it is how its leaving is noticed.
    public var wordEvery: TimeInterval = 3
    /// How many times it has come back since connecting.
    public private(set) var returns = 0
    private var gaveUp = false

    private var session: PhotoSource?
    /// The camera's list as it gave it: `rows` leaves out the files that it cannot describe.
    private var list: [UInt32] = []
    /// What was chosen on a card that is no longer as it was: chosen again as the camera tells of it.
    private var remembered: [Item] = []
    private let queue = DispatchQueue(label: "Fujilink.camera", qos: .userInitiated)
    private var filler: Task<Void, Never>?
    /// The place of each file in `rows`, and the first one that may be still to be asked for.
    private var places: [UInt32: Int] = [:]
    private var firstToAsk = 0
    /// The first one of which the camera may have said nothing yet.
    private var firstUntold = 0
    /// Where the last card is remembered; nil for the usual place, if settings are kept.
    public var memory: URL?
    private var memoryFile: URL? { memory ?? (keepsSettings ? CardMemory.defaultFile : nil) }
    /// What is on the screen goes first.
    private var onScreen: Set<UInt32> = []

    public init() {
        folder = Self.kept() ?? URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/Fujilink")
        openCard = { [devices] c, log in devices.session(c.id, named: c.name, log: log) }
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
    /// What is seen: everything but the hidden kinds. A file the camera has not told of yet keeps its place when nothing is hidden;
    /// with a kind hidden it waits until it is known, or a few films would come among hundreds of empty places.
    public var shown: [Row] { hidden.isEmpty ? rows : rows.filter { $0.item.map { !hidden.contains($0.kind) } ?? false } }
    public func count(_ k: Item.Kind) -> Int { rows.reduce(0) { $0 + ($1.item?.kind == k ? 1 : 0) } }
    /// What was chosen stays chosen while it is hidden: the kinds are for finding one's way, and the button says how many of those that
    /// it is going to copy are not seen.
    public func show(_ k: Item.Kind, _ on: Bool) { if on { hidden.remove(k) } else { hidden.insert(k) } }
    public var chosenUnseen: Int { hidden.isEmpty ? 0 : rows.reduce(0) { $0 + (selection.contains($1.id) && $1.item.map { hidden.contains($0.kind) } ?? true ? 1 : 0) } }
    /// Whether any of what is seen is chosen: «Select all» and «Select none» go by it, and touch nothing that is hidden.
    public var chosenSeen: Bool { shown.contains { selection.contains($0.id) } }
    /// With a kind hidden, not until the whole card is known: it would choose files of that kind.
    public var canChooseAll: Bool { hidden.isEmpty || listed }
    public func chooseAll() { if canChooseAll { selection.formUnion(shown.map(\.id)) } }
    public func chooseNone() { selection.subtract(shown.map(\.id)) }

    public func lookAtNetwork() { let m = Network.mayBeOnCamera; if m != mayBeOnCamera { mayBeOnCamera = m } }
    /// From now on, `connected` says what there is.
    public func lookForCards() {
        devices.onChange = { [weak self] in MainActor.assumeIsolated { self.map { $0.connected = $0.devices.list } } }
        devices.start()
    }

    /// Runs a piece of the conversation in the camera's thread and comes back with its result.
    private func ask<T>(_ s: PhotoSource, _ body: @escaping (PhotoSource) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try body(s) }) } }
    }

    // MARK: Connecting

    /// A new conversation by the same way as the last one, or nil if there is nobody to have it with now.
    private func another(_ log: SessionLog, first: Bool = false) -> PhotoSource? {
        switch route {
        case .wifi: return first || onNetwork() ? CameraSession(settings: settings, log: log) : nil
        case let .cable(c): return openCard(c, log)
        case .autoSave:
            var s = settings
            if !first { s.callTimeout = min(s.callTimeout, patience) }
            return AutoSaveSession(settings: s, log: log)
        }
    }

    public func connect(_ way: Route = .wifi) async {
        guard phase == .idle else { return }
        route = way
        (problem, result, rows, selection, copying) = (nil, [], [], [], (0, 0, "", 0))
        (places, firstToAsk, firstUntold, onScreen) = ([:], 0, 0, [])
        (returns, gaveUp, list, remembered) = (0, false, [], [])
        let log = SessionLog(folder: logFolder)
        self.log = log
        guard let s = another(log, first: true) else { problem = Tx.say(LinkError.unplugged); return }
        (session, phase) = (s, .opening(.connecting))
        do {
            let old = way == .wifi ? memoryFile.flatMap(CardMemory.init(from:)) : nil
            let (name, handles, all, first) = try await ask(s) { s in
                try s.open { step in DispatchQueue.main.async { if case .opening = self.phase { self.phase = .opening(step) } } }
                let more = try old.flatMap { try Self.newer(than: $0, on: s) }
                return (s.cameraName, s.handles, s.onTheCard, s.handles.enumerated().map { n, h in
                    Row(id: h, item: s.known(h) ?? more.flatMap { old?.item(n - $0, handle: h) })
                })
            }
            (camera, rows, list, phase, onTheCard) = (name, first, handles, .ready, all)
            // greeted over its Wi-Fi, it does not need the other
            if case .on = radio { stopRadio() }
            number()
            markAlready()
            filler = Task { await fill(s) }
        } catch { await end(error) }
    }

    // MARK: Where they were taken

    /// How many photos have been looked at of how many, while places are being noted; nil the rest of the time.
    @Published public private(set) var placing: (index: Int, of: Int)?
    private var placesStop: Stop?

    /// On the photos already copied to the folder, from the track that a telephone or a watch kept. The camera has no part in it.
    public func addPlaces(_ gpx: URL) async {
        guard placing == nil, phase != .copying else { return }
        let stop = Stop(), folder = folder, log = SessionLog(folder: logFolder)
        (placesStop, placing, problem, result) = (stop, (0, 0), nil, [])
        let r: Result<Places.Tally, Error> = await withCheckedContinuation { k in
            DispatchQueue.global(qos: .userInitiated).async {
                k.resume(returning: Result {
                    let track = try Track(gpx: gpx)
                    return Places.add(track, to: folder, log: log, stop: stop) { i, n in DispatchQueue.main.async { if self.placesStop === stop { self.placing = (i + 1, n) } } }
                })
            }
        }
        (placesStop, placing) = (nil, nil)
        switch r {
        case let .success(t):
            result = [("places.noted", t.noted), ("places.beside", t.beside), ("places.had", t.hadOne), ("places.away", t.away), ("places.undated", t.undated), ("places.failed", t.failed)]
                .filter { $0.1 > 0 }.map { String(format: Tx.t($0.0), $0.1) }
            if result.isEmpty { result = [Tx.t("places.none")] }
        case let .failure(e): problem = Tx.say(e)
        }
    }
    public func stopPlaces() { placesStop?.raise() }

    // MARK: Cameras that turn their Wi-Fi on over Bluetooth

    /// With a camera whose owner has told it to pair. It keeps this Mac's name.
    public func pair() async {
        await withRadio { w, tell in
            let (c, n) = try w.pair(progress: tell)
            return (c, n)
        }
    }
    public func wake(_ c: Paired) async { await withRadio { w, tell in (c, try w.wake(c, progress: tell)) } }
    public func forget(_ c: Paired) { paired.removeAll { $0.id == c.id }; keepPaired() }
    private func keepPaired() { if keepsSettings, let d = try? JSONEncoder().encode(paired) { UserDefaults.standard.set(d, forKey: Self.pairedKey) } }

    private func withRadio(_ body: @escaping (Waker, @escaping (Waker.Step) -> Void) throws -> (Paired, CameraNetwork)) async {
        guard phase == .idle, waker == nil else { return }
        let w = openRadio(SessionLog(folder: logFolder))
        (waker, problem, result, radio) = (w, nil, [], .working(.looking))
        let r: Result<(Paired, CameraNetwork), Error> = await withCheckedContinuation { k in
            queue.async { k.resume(returning: Result { try body(w) { s in DispatchQueue.main.async { if self.waker === w, case .working = self.radio { self.radio = .working(s) } } } }) }
        }
        switch r {
        case let .success((c, n)):
            radio = .on(n)
            paired.removeAll { $0.id == c.id }
            paired.append(c)
            keepPaired()
        case let .failure(e): (waker, radio, problem) = (nil, .quiet, Tx.say(e))
        }
    }

    /// Ends the connection, or stops what is under way.
    public func stopRadio() {
        if case .working = radio { waker?.stop.raise(); return }
        waker?.letGo()
        (waker, radio) = (nil, .quiet)
    }

    /// Back to the first page, once disconnected.
    public func forget() {
        guard phase == .idle else { return }
        (problem, result, rows, selection) = (nil, [], [], [])
        number()
    }

    private func number() { places = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) }) }

    /// While nothing else is asked of the camera: what is on the screen, then the rest, newest first. With nothing left, a word
    /// now and then: the camera hangs up on whoever says nothing.
    private func fill(_ s: PhotoSource) async {
        var quiet = Date(), summed = false
        while !Task.isCancelled, session === s {
            guard phase == .ready else { try? await Task.sleep(for: .milliseconds(50)); continue }
            do {
                if let h = next() {
                    try await glance(h, s)
                } else if !summed {
                    summed = true
                    remember()
                    let kinds = Dictionary(grouping: rows.compactMap(\.item)) { ($0.name as NSString).pathExtension.uppercased() }
                    s.log.write("on the card: " + kinds.map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", ")
                        + "; upright: \(rows.filter { [6, 8].contains($0.item?.orientation) }.count)")
                } else if quiet.timeIntervalSinceNow < -wordEvery {
                    try await ask(s) { try $0.stillHere() }
                } else {
                    try? await Task.sleep(for: .seconds(min(0.2, wordEvery)))
                    continue
                }
                quiet = Date()
            } catch {
                // in a task of its own: this one is cancelled on the way
                if session === s, phase == .ready { Task { await comeBackIdle(after: error) } }
                return
            }
        }
    }

    private func next() -> UInt32? {
        // from the top of the screen down
        if let i = onScreen.compactMap({ places[$0] }).filter({ !rows[$0].asked }).min() { return rows[i].id }
        // then what nobody has told of yet, and last the miniatures of what was remembered
        while firstUntold < rows.count, rows[firstUntold].item != nil { firstUntold += 1 }
        if firstUntold < rows.count { return rows[firstUntold].id }
        while firstToAsk < rows.count, rows[firstToAsk].asked { firstToAsk += 1 }
        return firstToAsk < rows.count ? rows[firstToAsk].id : nil
    }

    private func glance(_ h: UInt32, _ s: PhotoSource) async throws {
        let g = try await ask(s) { s -> (item: Item, thumbnail: Data?)? in
            // a file the camera cannot describe is left out; the others go on
            do { return try s.glance(h) } catch let e as LinkError where !e.endsTheConnection { return nil }
        }
        guard let i = places[h] else { return }
        guard let g else {
            rows.remove(at: i)
            selection.remove(h)
            (firstToAsk, firstUntold) = (min(firstToAsk, i), min(firstUntold, i))
            return number()
        }
        // not the one that was remembered here: nobody has chosen this one
        if let was = rows[i].item, !was.isSame(as: g.item) { selection.remove(h) }
        if let k = remembered.firstIndex(where: g.item.isSame) {
            remembered.remove(at: k)
            selection.insert(h)
        }
        var r = rows[i]
        r.asked = true
        (r.item, r.thumbnail, r.already) = (g.item, g.thumbnail.flatMap { Miniature.upright($0, of: g.item) }.map { NSImage(cgImage: $0, size: .zero) }, r.already || Copier(folder: folder).has(g.item))
        rows[i] = r
    }

    /// A cell has come onto the screen, or has left it.
    public func seen(_ h: UInt32) { onScreen.insert(h) }
    public func gone(_ h: UInt32) { onScreen.remove(h) }

    private func markAlready() { for i in rows.indices { rows[i].already = rows[i].item.map(Copier(folder: folder).has) ?? false } }

    // MARK: The camera leaves and comes back

    private enum Return: Equatable {
        /// It did not come back, or the person did not want to wait: the conversation is over, and has been told.
        case ended
        /// It came back, but its card is not as it was.
        case changed
        /// It came back with the same card: the number that each file had, and the one it has now.
        case same([UInt32: UInt32])
    }

    /// After a cut that nobody asked for. A camera goes to sleep, or the Mac goes back to its own network for a moment: instead of
    /// making the person begin again, it knocks until the camera answers, and everything is as it was. The caller says what the
    /// next phase is, unless it has ended.
    private func comeBack(after error: Error) async -> Return {
        guard patience > 0, !gaveUp, (error as? LinkError)?.mayPass == true else { await end(error); return .ended }
        filler?.cancel()
        phase = .returning(.connecting)
        if let s = session { _ = try? await ask(s) { $0.close() } }
        session = nil
        log?.write("the camera left (\(error)): waiting for it")
        let until = Date() + patience
        var wait = firstWait
        while !gaveUp, until.timeIntervalSinceNow > 0 {
            if let s = log.flatMap({ another($0) }) {
                session = s
                do {
                    let old = self.list, known = witnesses()
                    let (name, new, all, same) = try await ask(s) { s in
                        try s.open { step in DispatchQueue.main.async { if case .returning = self.phase { self.phase = .returning(step) } } }
                        return (s.cameraName, s.handles.map { Row(id: $0, item: s.known($0)) }, s.onTheCard, try Self.recognise(old.count, known, on: s))
                    }
                    returns += 1
                    onTheCard = all
                    let way = arrange(new, same && name == camera)
                    camera = name
                    log?.write("back: \(way == .changed ? "the card is not as it was" : "the same card"), \(new.count) files, \(old.count) before")
                    filler = Task { await fill(s) }
                    return way
                } catch let e as LinkError where e.mayPass && !gaveUp {
                    _ = try? await ask(s) { $0.close() }
                    session = nil
                    phase = .returning(.connecting)
                } catch {
                    await end(gaveUp ? LinkError.cancelled : error)
                    return .ended
                }
            }
            let next = Date() + min(wait, until.timeIntervalSinceNow)
            wait = min(wait * 2, 10)
            while !gaveUp, next.timeIntervalSinceNow > 0 { try? await Task.sleep(for: .milliseconds(20)) }
        }
        await end(gaveUp ? LinkError.cancelled : error)
        return .ended
    }

    /// With nothing being copied.
    private func comeBackIdle(after error: Error) async {
        switch await comeBack(after: error) {
        case .ended: return
        case .changed where !remembered.isEmpty: problem = Tx.t("e.changed")
        default: break
        }
        phase = .ready
    }

    /// Some files by which to know the card again: their place in the list, and what was known of them. The newest, the oldest and
    /// one in the middle, of those the camera had told of.
    private func witnesses() -> [(place: Int, item: Item)] {
        let known = list.indices.compactMap { n in places[list[n]].flatMap { rows[$0].item }.map { (place: n, item: $0) } }
        guard let first = known.first, let last = known.last else { return [] }
        return [first, known[known.count / 2], last]
    }

    /// How many photos the card has that were not on the one remembered; nil if it is not the same card, or some were deleted.
    nonisolated private static func newer(than old: CardMemory, on s: PhotoSource) throws -> Int? {
        let known = (0..<old.count).compactMap { n in old.item(n, handle: 0).map { (place: n, item: $0) } }
        guard old.isOf(s.cameraName), let first = known.first, let last = known.last, s.handles.count >= old.count else { return nil }
        let same = try recognise(old.count, [first, known[known.count / 2], last], on: s)
        s.log.write("remembered: \(known.count) of \(old.count) files, \(same ? "the same card, with \(s.handles.count - old.count) more" : "but this card is another")")
        return same ? s.handles.count - old.count : nil
    }

    /// For the next time. Also when it has not told of everything: that much is known.
    private func remember() {
        guard route == .wifi, let file = memoryFile, !rows.isEmpty else { return }
        let m = CardMemory(camera: camera, items: list.map { places[$0].flatMap { rows[$0].item } })
        do { try m.save(to: file) } catch { log?.write("the card is not remembered: \(error)") }
    }

    /// Whether the card is the one there was, perhaps with more photos: those are the newest, so they come first in the list and
    /// all the others move the same number of places.
    nonisolated private static func recognise(_ old: Int, _ known: [(place: Int, item: Item)], on s: PhotoSource) throws -> Bool {
        let more = s.handles.count - old
        guard more >= 0, !known.isEmpty else { return false }
        for (place, item) in known {
            do { guard try s.info(s.handles[place + more], realSize: false).isSame(as: item) else { return false } } catch let e as LinkError where !e.endsTheConnection { return false }
        }
        return true
    }

    /// The rows for the camera's new list, with what was known of each file and what was chosen; if the card is another, from
    /// nothing, and what was chosen is looked for as the camera tells of its files.
    private func arrange(_ new: [Row], _ same: Bool) -> Return {
        defer { list = new.map(\.id); (firstToAsk, firstUntold) = (0, 0); onScreen = []; number(); markAlready() }
        guard same else {
            remembered += rows.filter { selection.contains($0.id) }.compactMap(\.item)
            (rows, selection) = (new, [])
            return .changed
        }
        let more = new.count - list.count, now = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1, new[$0 + more].id) })
        // what it would not describe is asked about again: it may have been leaving already
        let old = Dictionary(uniqueKeysWithValues: rows.map { (now[$0.id]!, $0) })
        rows = new.map { fresh in
            guard let r = old[fresh.id] else { return fresh }
            var n = Row(id: fresh.id)
            (n.item, n.thumbnail, n.already, n.asked) = (r.item, r.thumbnail, r.already, r.asked)
            return n
        }
        selection = Set(selection.compactMap { now[$0] })
        return .same(now)
    }

    // MARK: Copying

    /// A photo that is not the one that was chosen, though it has its number.
    private struct NotThatOne: Error {}

    public func copy(_ handles: [UInt32]) async {
        guard phase == .ready, !handles.isEmpty else { return }
        (phase, problem, result, returns) = (.copying, nil, [], 0)
        let copier = Copier(folder: folder)
        var copied: [URL] = [], there = 0, reduced = 0, failed: [String] = []
        var left = handles, done = 0
        /// Of the file under way: what the camera says of it, how much has arrived, and how many cuts in a row have brought nothing.
        var item: Item?, arrived = 0, vain = 0
        /// Files in a row that the camera has not given a byte of.
        var given = 0
        func finish() { report(copied.count, there, reduced, failed) }
        func next() { left.removeFirst(); done += 1; (item, arrived, vain) = (nil, 0, 0) }
        while let h = left.first {
            guard let s = session, let i = places[h] else { next(); continue }
            let expected = rows[i].item, k = done + 1
            copying = (k, handles.count, expected?.name ?? "", arrived > 0 ? copying.fraction : 0)
            let had = arrived
            do {
                let (o, _) = try await ask(s) { s -> (Copier.Outcome, Item) in
                    let it = try s.info(h, realSize: true)
                    if let expected, !it.isSame(as: expected) { throw NotThatOne() }
                    DispatchQueue.main.async { item = it; if self.copying.index == k { self.copying.name = it.name } }
                    return (try copier.copy(it, from: s, goesOn: self.patience > 0) { n, size in
                        DispatchQueue.main.async { arrived = max(arrived, n); if self.copying.index == k { self.copying.fraction = Double(n) / Double(size) } }
                    }, it)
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
                given = 0
                next()
            } catch let e as CopyError {
                failed.append(Tx.say(e))
                if case .damaged = e { next(); continue }  // the next one may be fine; without room or disk, none will
                break
            } catch is NotThatOne {
                remembered += left.compactMap { places[$0].flatMap { rows[$0].item } }
                _ = arrange(list.map { Row(id: $0, item: s.known($0)) }, false)
                finish()
                (problem, phase) = (Tx.t("e.changed"), .ready)
                return
            } catch {
                // what the camera's thread has said on its way here
                await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
                vain = arrived > had ? 0 : vain + 1
                // it told of this file and now says no: an X-T30 II said so in the middle of a copy (200F, 31-12-2026) and the
                // files left were not copied. It is taken for leaving; if it is only this file, three times are enough
                var why = error, denied = false
                if let e = error as? LinkError, case .answered = e { (why, denied) = (LinkError.closed, true); log?.write("while copying: \(e)") }
                if vain == 3, let it = item ?? expected {
                    // three cuts at the same byte: it may be this file. The next one, unless the same happened with the last
                    copier.forget(it)
                    given += 1
                    if given < 2 { failed.append(String(format: Tx.t(denied ? "e.denied" : "e.cuts"), it.name)); next() }
                }
                let stuck = given >= 2
                if stuck || vain > 3 { finish(); return await end(why) }
                let before = left.compactMap { places[$0].flatMap { rows[$0].item } }
                switch await comeBack(after: why) {
                case .ended:
                    if let item { copier.forget(item) }
                    return finish()
                case .changed:
                    if let item { copier.forget(item) }
                    remembered += before.filter { b in !remembered.contains { $0.isSame(as: b) } }
                    finish()
                    (problem, phase) = (Tx.t("e.changed"), .ready)
                    return
                case let .same(now):
                    left = left.compactMap { now[$0] }
                    phase = .copying
                }
            }
        }
        finish()
        phase = .ready
    }

    private func report(_ copied: Int, _ there: Int, _ reduced: Int, _ failed: [String]) {
        result = copied + there > 0 ? [String(format: Tx.t("done"), copied, there)] : []
        if returns > 0 { result.append(String(format: Tx.t("returned"), returns)) }
        if reduced > 0 { result.append(String(format: Tx.t("reduced"), reduced)) }
        if !failed.isEmpty { result.append(String(format: Tx.t("failed"), failed.count)); result += failed.prefix(3) }
    }

    // MARK: Leaving

    public func stop() {
        if case .returning = phase { gaveUp = true }
        session?.stop.raise()
    }

    public func disconnect() async {
        guard phase == .ready else { return }
        await end(nil)
    }

    private func end(_ error: Error?) async {
        filler?.cancel()
        remember()
        phase = .closing
        if let s = session { _ = try? await ask(s) { $0.close() } }
        session = nil
        if let error { problem = Tx.say(error); log?.write("shown: \(error)") }
        // what was on the card is still listed after a cut, but nothing can be asked for
        phase = .idle
    }

    /// When the app is closed: stops what is under way and says goodbye, for three seconds at most.
    public func closeNow() {
        gaveUp = true
        guard let s = session else { return }
        s.stop.raise()
        let done = DispatchSemaphore(value: 0)
        queue.async { s.close(); done.signal() }
        _ = done.wait(timeout: .now() + 4)
        session = nil
    }
}
