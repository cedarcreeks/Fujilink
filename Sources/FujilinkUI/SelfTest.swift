import AppKit
import FujilinkKit

/// `Fujilink --self-test REPORT.json`: drives the app as a person does, through the same calls as the window's controls,
/// against a simulated camera, and writes what it saw (and the window's pictures next to it). True only if every step did
/// what it should. The person's folder and settings are not touched.
@MainActor
public enum SelfTest {
    /// `card`: the name of a card connected to the Mac with the made-up files, which the app sees and copies as any other.
    public static func run(_ m: LinkModel, report: URL, card: String? = nil) async -> Bool {
        var steps: [[String: Any]] = [], ok = true
        func step(_ name: String, _ pass: Bool, _ detail: [String: Any] = [:]) {
            ok = ok && pass
            steps.append(detail.merging(["step": name, "pass": pass]) { $1 })
        }
        let dir = report.deletingLastPathComponent(), copies = dir.appendingPathComponent("copies-\(getpid())")
        let language = UserDefaults.standard.string(forKey: Tx.languageKey)
        defer {
            UserDefaults.standard.set(language, forKey: Tx.languageKey)
            try? FileManager.default.removeItem(at: copies)
        }
        (m.keepsSettings, m.logFolder, m.folder) = (false, nil, copies)
        // the pictures do not have the window's background: in a dark one, the words would be white on nothing
        NSApp.appearance = NSAppearance(named: .aqua)
        func until(_ seconds: Double, _ what: () -> Bool) async -> Bool {
            let end = Date() + seconds
            while !what() { if end.timeIntervalSinceNow < 0 { return false }; try? await Task.sleep(for: .milliseconds(10)) }
            return true
        }
        func picture(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(300))
            guard let v = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })?.contentView,
                  let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return step("picture \(name)", false) }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        func camera(_ how: SimulatedCamera.Behaviour, _ n: Int = 24) -> SimulatedCamera {
            let c = SimulatedCamera(files: SampleCard.files(n), behaviour: how)!
            (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", c.port, 0.05, 0.05)
            (m.settings.answerTimeout, m.settings.pieceTimeout, m.settings.connectTimeout) = (2, 2, 1)
            return c
        }
        _ = await until(5) { NSApp.windows.contains { $0.isVisible } }

        // packaged, macOS keeps it to its places: it cannot look at the person's folders, nor leave a file in them
        if Bundle.main.bundlePath.hasSuffix(".app") {
            let home = URL(fileURLWithPath: SessionLog.home), stray = home.appendingPathComponent("Fujilink-was-here")
            let reads = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) != nil, writes = (try? Data([1]).write(to: stray)) != nil
            if writes { try? FileManager.default.removeItem(at: stray) }
            let logs = SessionLog(folder: SessionLog.defaultFolder)
            logs.write("the app's own test")
            let logged = logs.url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains("own test") == true
            if let u = logs.url { try? FileManager.default.removeItem(at: u) }
            let pictures = home.appendingPathComponent("Pictures/Fujilink-test-\(getpid())")
            let pictured = (try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)) != nil
            try? FileManager.default.removeItem(at: pictures)
            step("keeps to its places", !reads && !writes && logged && pictured, ["reads": reads, "writes": writes, "log": logged, "pictures": pictured])
        }

        // the pictures with the folder that everyone has; nothing is copied to it
        let usual = URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/Fujilink")
        m.folder = usual
        for l in Language.allCases.reversed() {
            UserDefaults.standard.set(l.rawValue, forKey: Tx.languageKey)
            await picture("1_guide_\(l.rawValue)")
        }

        m.folder = copies
        // nobody there
        (m.settings.host, m.settings.port, m.settings.connectTimeout) = ("127.0.0.1", 9, 0.5)
        await m.connect()
        step("nobody answers", m.phase == .idle && m.problem == Tx.t("e.connect"), ["said": m.problem ?? ""])
        await picture("2_nobody")

        // a camera that asks for OK, and its whole card
        var how = SimulatedCamera.Behaviour()
        (how.waitsForOK, how.pause) = (20, 0.002)
        var cam = camera(how)
        let opening = Task { await m.connect() }
        let asked = await until(5) { m.phase == .opening(.waitingForOK) }
        await picture("3_press_ok")
        await opening.value
        step("asks for OK and connects", asked && m.phase == .ready && m.camera == "X-T30 II", ["phase": "\(m.phase)", "camera": m.camera])
        step("the whole card has its place at once", m.rows.count == 24 && m.told < 24, ["rows": m.rows.count, "told": m.told])
        let listed = await until(10) { m.listed && m.rows.allSatisfy { $0.thumbnail != nil } }
        step("lists the card with its miniatures", listed && m.rows.count == 24, ["rows": m.rows.count, "miniatures": m.rows.filter { $0.thumbnail != nil }.count])
        let dates = m.rows.compactMap { $0.item?.taken }
        step("newest first", dates.count == 24 && dates == dates.sorted(by: >) && m.rows.first?.id == 1)

        // by kind: what is hidden is neither seen nor new; what was chosen stays so, and is counted apart
        let films = m.rows.filter { $0.item?.kind == .film }.map(\.id), raws = m.rows.filter { $0.item?.kind == .raw }.map(\.id)
        m.chooseAll()
        let every = m.selection.count
        m.show(.jpeg, false)
        let left1 = Set(m.shown.map(\.id)), chosen1 = m.selection, unseen1 = m.chosenUnseen
        m.folder = usual
        await picture("4b_without_jpeg")
        m.folder = copies
        m.show(.film, false)
        // «Select none» and «Select all» are of what is seen
        m.chooseNone()
        let kept = m.selection.count, none = m.chosenSeen
        m.selection = []
        m.chooseAll()
        let chosen2 = m.selection, new2 = Set(m.newOnes)
        for k in Item.Kind.allCases { m.show(k, true) }
        step("shows and hides by kind", every == 24 && films.count == 1 && raws.count == 3 && m.count(.jpeg) == 20
             && left1 == Set(films + raws) && chosen1.count == 24 && unseen1 == 20 && kept == 21 && !none && m.chosenUnseen == 0 && chosen2 == Set(raws) && new2 == Set(raws) && m.shown.count == 24,
             ["all": every, "without JPEG": left1.count, "still chosen": chosen1.count, "of them hidden": unseen1, "after none": kept, "only RAF": chosen2.count, "new": new2.count, "again": m.shown.count])

        // some, chosen by hand
        m.selection = Set(m.rows.prefix(5).map(\.id))
        m.folder = usual
        await picture("4_gallery")
        m.folder = copies
        var arrived: [URL] = []
        m.onCopied = { arrived.append($0) }
        await m.copy(m.rows.map(\.id).filter(m.selection.contains))
        step("copies the chosen ones", arrived.count == 5 && m.selection.isEmpty && m.rows.filter(\.already).count == 5 && m.problem == nil,
             ["copied": arrived.count, "result": m.result])
        // the rest
        await m.copy(m.newOnes)
        let sample = SampleCard.files(24)
        let same = sample.values.allSatisfy { f in arrived.contains { $0.lastPathComponent == f.name && (try? Data(contentsOf: $0)) == Data(f.data) } }
        step("copies what is new, identical", arrived.count == 24 && same && m.newOnes.isEmpty, ["copied": arrived.count, "identical": same])
        await picture("5_copied")
        // left alone for a while, the camera keeps hearing from us
        let before = cam.orders.count
        try? await Task.sleep(for: .seconds(4))
        step("does not go silent", cam.orders.count > before && m.phase == .ready)
        await m.disconnect()
        cam.waitForSilence()
        step("says goodbye", cam.politeEnds == 1 && m.phase == .idle, ["goodbyes": cam.politeEnds])
        step("nothing said that is not on the list", cam.violations.isEmpty, ["violations": cam.violations])
        cam.shutDown()

        // a camera that counts its RAF files and does not give them, in the two galleries it may open: the window says how many
        for g in [Order.Gallery.current, .remote] {
            how = .init(); (how.refusesRaw, how.refusesHandles) = (true, true)
            cam = camera(how)
            m.settings.gallery = g
            await m.connect()
            let all = await until(10) { m.listed }
            if g == .current { await picture("9_no_raf") }
            step("says how many files the camera keeps, gallery \(g.rawValue)", all && m.rows.count == 21 && m.kept == 3 && m.count(.raw) == 0,
                 ["rows": m.rows.count, "kept": m.kept])
            await m.disconnect()
            cam.shutDown()
        }
        m.settings.gallery = nil

        // a camera as slow as a real one (X-T30 II, first test: 0.6 s for a photo's details with its length), with 300 photos:
        // what is on the screen arrives first, also after jumping to the end
        func scroller(_ v: NSView?) -> NSScrollView? {
            guard let v else { return nil }
            if let s = v as? NSScrollView, (s.documentView?.frame.height ?? 0) > s.frame.height { return s }
            return v.subviews.lazy.compactMap(scroller).first
        }
        let few = SampleCard.files(8)
        let many = Dictionary(uniqueKeysWithValues: (1...300).map { n -> (UInt32, SimulatedCamera.File) in
            var f = few[UInt32(n % 2 + 1)]!
            f.name = String(format: "DSCF%04d.JPG", 301 - n)
            f.date = String(format: "202612%02dT%02d0000", 1 + (300 - n) / 24, (300 - n) % 24)
            return (UInt32(n), f)
        })
        how = .init(); (how.detailsWhole, how.detailsQuick, how.pause) = (0.6, 0.15, 0.01)
        cam = SimulatedCamera(files: many, behaviour: how)!
        m.settings.port = cam.port
        await m.connect()
        var from = Date()
        // half told of: with a kind hidden, what is not known yet takes no place (307 empty ones were seen with a real card), and nothing can be chosen blindly
        let some = await until(12) { m.told >= 3 }
        m.show(.film, false)
        m.chooseAll()
        let known = m.rows.filter { $0.item != nil && $0.item?.kind != .film }.map(\.id)
        step("a kind is hidden before knowing the whole card", some && m.shown.map(\.id) == known && known.count < m.rows.count && !m.listed
             && m.selection.isEmpty && !m.canChooseAll, ["shown": m.shown.count, "known": known.count, "on the card": m.rows.count, "chosen": m.selection.count])
        m.show(.film, true)
        step("with nothing hidden every file has its place", m.shown.count == m.rows.count && !m.listed)
        let top = m.rows.prefix(12).map(\.id), end = m.rows.suffix(12).map(\.id)
        func here(_ ids: [UInt32]) -> Bool { m.rows.allSatisfy { !ids.contains($0.id) || $0.thumbnail != nil } }
        let first = await until(12) { here(top) }, firstTook = -from.timeIntervalSinceNow
        await picture("7_slow_camera")
        let scroll = NSApp.windows.lazy.compactMap { scroller($0.contentView) }.first
        if let scroll, let d = scroll.documentView {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: d.isFlipped ? d.frame.height - scroll.contentView.bounds.height : 0))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        from = Date()
        let last = await until(12) { here(end) }, lastTook = -from.timeIntervalSinceNow, told = m.told
        await picture("8_the_end_of_the_list")
        step("a slow camera: the screen comes first", first && last && firstTook < 6 && lastTook < 8 && told < 150,
             ["top": firstTook, "end": lastTook, "told": told, "of": m.rows.count, "scrolled": scroll != nil])
        await m.disconnect()
        cam.waitForSilence()
        step("and nothing odd was said to it", cam.politeEnds == 1 && cam.violations.isEmpty, ["violations": cam.violations])
        cam.shutDown()

        // 7 films among 300: seen alone they are a page of 7, without an empty stretch to scroll through, also from the end of the list
        cam = SimulatedCamera(files: many.mapValues { f in
            var f = f
            if let n = Int(f.name.dropFirst(4).prefix(4)), n % 40 == 0 { f.name = String(format: "DSCF%04d.MP4", n) }
            return f
        }, behaviour: .init())!
        m.settings.port = cam.port
        await m.connect()
        let whole = await until(20) { m.listed }
        func gallery(_ v: NSView?) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v?.subviews.flatMap(gallery) ?? [] }
        func page() -> (long: Double, seen: Double, at: Double) {
            guard let g = NSApp.windows.flatMap({ gallery($0.contentView) }).max(by: { $0.frame.height * $0.frame.width < $1.frame.height * $1.frame.width }) else { return (-1, 0, 0) }
            return (Double(g.documentView?.frame.height ?? -1), Double(g.contentView.bounds.height), Double(g.contentView.bounds.minY))
        }
        if let g = NSApp.windows.lazy.compactMap({ scroller($0.contentView) }).first, let d = g.documentView {
            g.contentView.scroll(to: NSPoint(x: 0, y: d.frame.height - g.contentView.bounds.height))
            g.reflectScrolledClipView(g.contentView)
        }
        _ = await until(1) { false }
        let allOfThem = page()
        m.show(.jpeg, false)
        _ = await until(1) { false }
        let alone = page()
        await picture("8b_only_the_films")
        step("only the films, and no empty page after them", whole && allOfThem.long > 3 * allOfThem.seen && allOfThem.at > 0 && m.shown.count == 7
             && alone.long > 0 && alone.long <= alone.seen + 1 && abs(alone.at) < 1,
             ["shown": m.shown.count, "page before": allOfThem.long, "page after": alone.long, "window": alone.seen, "at": alone.at])
        m.show(.jpeg, true)
        await m.disconnect()
        cam.shutDown()

        // stopping in the middle, and the camera hanging up
        try? FileManager.default.removeItem(at: copies)
        how = .init(); how.pause = 0.02
        cam = camera(how)
        await m.connect()
        _ = await until(10) { m.listed }
        let copying = Task { await m.copy(m.newOnes) }
        _ = await until(10) { m.copying.index >= 3 }
        m.stop()
        await copying.value
        cam.waitForSilence()
        let left = (FileManager.default.enumerator(at: copies, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { $0.lastPathComponent.hasSuffix("part") }
        step("stops without leaving anything halfway", m.phase == .idle && m.problem == Tx.t("e.cancelled") && left.isEmpty && cam.politeEnds == 1 && cam.violations.isEmpty,
             ["said": m.problem ?? "", "left": left.map(\.lastPathComponent), "goodbyes": cam.politeEnds, "result": m.result])
        cam.shutDown()
        // the camera leaves in the middle of a copy: the window says so, waits and goes on by itself
        how = .init(); (how.hangsUpAfterPieces, how.hangsUpVisits) = (4, 1)
        cam = camera(how)
        (m.firstWait, m.patience) = (0.05, 20)
        var near = true
        m.onNetwork = { near }
        await m.connect()
        _ = await until(10) { m.listed }
        near = false
        let going = Task { await m.copy(m.newOnes) }
        let away = await until(10) { m.phase == .returning(.connecting) }
        await picture("6b_waiting_for_the_camera")
        near = true
        await going.value
        step("goes on by itself after a cut", away && m.phase == .ready && m.problem == nil && m.newOnes.isEmpty && m.returns == 1, ["result": m.result, "said": m.problem ?? ""])
        await picture("6c_back")
        await m.disconnect()
        cam.shutDown()
        try? FileManager.default.removeItem(at: copies)
        how = .init(); how.hangsUpAfterPieces = 4
        cam = camera(how)
        m.patience = 0
        await m.connect()
        _ = await until(10) { m.listed }
        await m.copy(m.newOnes)
        step("says that the camera hung up", m.phase == .idle && m.problem == Tx.t("e.closed") && !m.rows.isEmpty, ["said": m.problem ?? "", "result": m.result])
        await picture("6_hung_up")
        cam.shutDown()

        // a camera that sends its photos: from inside the sandbox, it can call
        try? FileManager.default.removeItem(at: copies)
        m.forget()
        try? await Task.sleep(for: .milliseconds(300))
        m.explainsSending = true
        await picture("12_waiting_for_a_call")
        how = .init(); how.state = 3
        cam = camera(how)
        cam.callsThisMac(m.settings)
        await m.connect(.autoSave)
        let gave = await until(10) { m.listed }
        arrived = []
        await m.copy(m.newOnes)
        let sent = SampleCard.files(24).values.allSatisfy { f in arrived.contains { $0.lastPathComponent == f.name && (try? Data(contentsOf: $0)) == Data(f.data) } }
        step("copies what a camera sends, RAF too", gave && arrived.count == 24 && sent && m.count(.raw) == 3 && m.phase == .ready, ["copied": arrived.count, "said": m.problem ?? "", "result": m.result])
        await m.disconnect()
        cam.waitForSilence()
        step("nothing else was said to it", cam.violations.isEmpty && cam.politeEnds == 1, ["violations": cam.violations])
        cam.shutDown()
        m.explainsSending = false

        // a camera that turns its Wi-Fi on over Bluetooth. The radio is not there either: with the real one, macOS would ask the person
        m.forget()
        m.openRadio = Waker.simulated
        // with the first page already there, as whoever presses it finds it
        try? await Task.sleep(for: .milliseconds(300))
        m.explainsPairing = true
        for l in Language.allCases.reversed() {
            UserDefaults.standard.set(l.rawValue, forKey: Tx.languageKey)
            await picture("13_pairing_\(l.rawValue)")
        }
        await m.pair()
        var given = false
        if case let .on(n) = m.radio { given = n.password != nil }
        await picture("14_the_cameras_network")
        cam = camera(.init())
        await m.connect()
        step("pairs, says the network and lets go once connected", given && m.phase == .ready && m.radio == .quiet && m.paired.count == 1, ["given": given, "said": m.problem ?? ""])
        await m.disconnect()
        cam.shutDown()
        m.paired.forEach(m.forget)
        m.explainsPairing = false

        // through macOS, from inside the sandbox
        if let card {
            try? FileManager.default.removeItem(at: copies)
            m.forget()
            m.lookForCards()
            let seen = await until(10) { m.connected.contains { $0.name == card } }
            await picture("10_a_card")
            if let c = m.connected.first(where: { $0.name == card }) { await m.connect(.cable(c)) }
            let whole = await until(20) { !m.rows.isEmpty && m.rows.allSatisfy { $0.thumbnail != nil || $0.item?.kind == .raw } }
            // the card's film is one that macOS made, of ten frames in a second
            let film = m.rows.first { $0.item?.kind == .film }
            step("sees a card and lists it", seen && whole && m.rows.count == 24 && m.count(.raw) == 3 && m.kept == 0 && film?.item?.lasts == "0:01" && film?.thumbnail != nil,
                 ["seen": seen, "rows": m.rows.count, "film": film?.item?.lasts ?? "no length", "said": m.problem ?? ""])
            for k in [Item.Kind.jpeg, .raw] { m.show(k, false) }
            await picture("10b_how_long_it_lasts")
            for k in Item.Kind.allCases { m.show(k, true) }
            arrived = []
            await m.copy(m.newOnes)
            let good = SampleCard.files(24).values.filter { !$0.name.hasSuffix("MOV") }
                .allSatisfy { f in arrived.contains { $0.lastPathComponent == f.name && (try? Data(contentsOf: $0)) == Data(f.data) } }
            step("copies a card, identical", arrived.count == 24 && good && m.phase == .ready && m.newOnes.isEmpty, ["copied": arrived.count, "result": m.result, "said": m.problem ?? ""])
            await picture("11_the_card_copied")
            await m.disconnect()
        }

        if let d = try? JSONSerialization.data(withJSONObject: ["pass": ok, "steps": steps], options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: report) }
        for s in steps where s["pass"] as? Bool != true { print("FAIL: \(s)") }
        print("self-test: \(steps.count) steps, \(ok ? "ok" : "FAILED")")
        return ok
    }
}
