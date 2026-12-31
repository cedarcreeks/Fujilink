// The camera leaves in the middle (it goes to sleep, or out of reach): the window comes back to it by itself, goes on where it
// was and keeps what was chosen; and what it copies is always what was chosen, also when the card has changed meanwhile.
import Foundation
@testable import FujilinkKit
import FujilinkUI

@MainActor
func returning() async {
    typealias Files = [UInt32: SimulatedCamera.File]
    let sample = SampleCard.files(12)
    func until(_ seconds: Double, _ what: () -> Bool) async -> Bool {
        let end = Date() + seconds
        while !what() { if end.timeIntervalSinceNow < 0 { return false }; try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }
    func model(_ cam: SimulatedCamera) -> LinkModel {
        let m = LinkModel()
        (m.keepsSettings, m.logFolder, m.folder) = (false, nil, tmp.appendingPathComponent(UUID().uuidString))
        (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", cam.port, 0, 0.01)
        (m.settings.answerTimeout, m.settings.pieceTimeout, m.settings.connectTimeout, m.settings.acceptTimeout) = (0.5, 0.5, 0.5, 2)
        (m.onNetwork, m.patience, m.firstWait, m.wordEvery) = ({ true }, 10, 0.05, 0.05)
        return m
    }
    /// Everything in the folder, also what is hidden.
    func all(_ m: LinkModel) -> [String: Data] {
        let u = (try? FileManager.default.contentsOfDirectory(at: m.folder, includingPropertiesForKeys: nil)) ?? []
        return Dictionary(uniqueKeysWithValues: u.map { ($0.lastPathComponent, (try? Data(contentsOf: $0)) ?? Data()) })
    }
    func expected(_ f: some Sequence<SimulatedCamera.File>) -> [String: Data] { Dictionary(uniqueKeysWithValues: f.map { ($0.name, Data($0.data)) }) }
    func open(_ how: SimulatedCamera.Behaviour = .init(), _ card: Files) async -> (SimulatedCamera, LinkModel) {
        let cam = SimulatedCamera(files: card, behaviour: how)!, m = model(cam)
        await m.connect()
        let listed = await until(10) { m.listed }
        check(listed && m.rows.count == card.count, "the card is not listed: \(m.phase), \(m.told) of \(m.rows.count)")
        return (cam, m)
    }
    /// The card with `n` more photos, the newest with the lowest numbers, as an X-T30 II does: all the others move.
    func later(_ card: Files, _ n: Int) -> Files {
        var out: Files = [:]
        for (h, f) in card { out[h + UInt32(n)] = f }
        for k in 1...n {
            out[UInt32(k)] = .init(name: String(format: "DSCF%04d.JPG", 9900 + n - k), date: String(format: "20261229T10%02d00", n - k), data: photo,
                                   thumbnail: miniature, width: 900, height: 600)
        }
        return out
    }

    // one cut in the middle of a long file: it goes on by itself, from the same place
    for limit in [1, 4, 9] {
        var how = SimulatedCamera.Behaviour()
        (how.hangsUpAfterPieces, how.hangsUpVisits) = (limit, 1)
        let (cam, m) = await open(how, sample)
        await m.copy(m.newOnes)
        check(m.phase == .ready && m.problem == nil && m.newOnes.isEmpty, "a cut after \(limit) pieces: \(m.phase), \(m.problem ?? ""), \(m.newOnes.count) left")
        check(all(m) == expected(sample.values), "a cut after \(limit) pieces: \(all(m).keys.sorted())")
        check(m.returns == 1 && cam.visits == 2, "a cut after \(limit) pieces: \(m.returns) returns, \(cam.visits) conversations")
        // nothing that had arrived is asked for again, but the odd bytes of the overlap
        let asked = cam.orders.filter { $0.code == 0x101B }, bytes = asked.reduce(0) { $0 + Int($1.parameters[2]) }
        let size = sample.values.reduce(0) { $0 + $1.data.count }
        check(bytes <= size + 512 + Int(Order.window), "a cut after \(limit) pieces: \(bytes) bytes asked for \(size)")
        await m.disconnect()
        cam.waitForSilence()
        check(cam.violations.isEmpty && cam.politeEnds == 1, "a cut after \(limit) pieces: \(cam.violations), \(cam.politeEnds)")
        cam.shutDown()
    }

    // it says no to what it had told of, while it is being switched off, and only then leaves: it is waited for all the same
    for more in [0, 1, 2, 5, 9] {
        var how = SimulatedCamera.Behaviour()
        how.deniesAfter = 2 + sample.count * 2 + more  // the first and the last, and then all of them
        let (cam, m) = await open(how, sample)
        await m.copy(m.newOnes)
        check(m.phase == .ready && m.problem == nil && m.returns == 1 && all(m) == expected(sample.values),
              "denied after \(more) questions: \(m.phase), \(m.problem ?? ""), \(m.returns) returns, \(all(m).count) of \(sample.count) files, \(m.result)")
        check(cam.violations.isEmpty, "denied after \(more) questions: \(cam.violations)")
        cam.shutDown()
    }
    // the same while it tells of its files: none is missing afterwards
    for told in [1, 7, 16] {
        var how = SimulatedCamera.Behaviour()
        how.deniesAfter = told
        let cam = SimulatedCamera(files: sample, behaviour: how)!, m = model(cam)
        await m.connect()
        let whole = await until(5) { m.returns == 1 && m.listed && m.rows.count == sample.count }
        check(whole && m.rows.allSatisfy { sample[$0.id]?.name == $0.item?.name }, "denied while listing, after \(told): \(m.phase), \(m.told) told of \(m.rows.count) rows, \(sample.count) files")
        cam.shutDown()
    }
    // one file that it never gives: it is said, and the others are copied
    do {
        var how = SimulatedCamera.Behaviour()
        how.deniesWhole = sample[5]!.name
        let (cam, m) = await open(how, sample)
        await m.copy(m.newOnes)
        check(m.phase == .ready && all(m) == expected(sample.values.filter { $0.name != sample[5]!.name }), "one never given: \(m.phase), \(m.problem ?? ""), \(all(m).count) files")
        check(m.result.contains { $0.contains(sample[5]!.name) } && cam.visits <= 4, "one never given: \(m.result), \(cam.visits) conversations")
        cam.shutDown()
    }

    let renamed0 = Files(uniqueKeysWithValues: sample.map { h, f in
        (h, .init(name: f.name, date: "20250101T00\(String(format: "%02d", h))00", data: photo, thumbnail: miniature, width: 900, height: 600))
    })
    let fewer0 = Files(uniqueKeysWithValues: later(sample, 2).filter { $0.key != 6 && $0.key != 7 }.map { h, f in (h > 7 ? h - 2 : h, f) })
    // the last card is remembered: the list is whole as soon as one connects, and never says what is not so
    do {
        let file = tmp.appendingPathComponent("card-\(UUID().uuidString).json")
        /// What the window knows before the camera has been asked about anything else, and how many times it was asked.
        func connect(_ card: Files, _ what: String, whole: Bool = true) async -> (known: Int, wrong: Int, asked: Int) {
            let cam = SimulatedCamera(files: card, behaviour: .init())!, m = model(cam)
            m.memory = file
            await m.connect()
            let asked = cam.orders.filter { $0.code == 0x1008 }.count
            let wrong = m.rows.filter { r in r.item.map { $0.name != card[r.id]?.name } ?? false }.count, known = m.told
            if whole {
                let listed = await until(10) { m.listed }
                check(listed && m.rows.count == card.count && m.rows.allSatisfy { $0.item?.name == card[$0.id]?.name }, "\(what): \(m.told) of \(m.rows.count), \(card.count) files")
            }
            await m.disconnect()
            cam.waitForSilence()
            check(cam.violations.isEmpty, "\(what): \(cam.violations)")
            cam.shutDown()
            return (known, wrong, asked)
        }
        var r = await connect(sample, "the first time")
        check(r.known == 0, "the first time: \(r)")
        r = await connect(sample, "the same card")
        check(r.known == 12 && r.wrong == 0 && r.asked <= 5, "the same card: \(r)")
        r = await connect(later(sample, 3), "three photos more")
        check(r.known == 12 && r.wrong == 0 && r.asked <= 5, "three photos more: \(r)")
        r = await connect(fewer0, "some deleted")
        check(r.known == 0, "some deleted: \(r)")
        r = await connect(renamed0, "another card")
        check(r.known == 0, "another card: \(r)")
        // left before it had told of everything
        try? FileManager.default.removeItem(at: file)
        _ = await connect(sample, "left at once", whole: false)
        r = await connect(sample, "after leaving at once")
        check(r.wrong == 0, "after leaving at once: \(r)")
        for broken in ["", "{}", "[1,2", "{\"camera\":\"X-T30 II\",\"files\":[{\"name\":3}]}"] {
            try? Data(broken.utf8).write(to: file)
            r = await connect(sample, "a broken memory")
            check(r.known == 0, "a broken memory: \(r)")
        }
        // whatever is taken and deleted between two times, nothing wrong is ever shown
        var dice = Rng(s: 311), card = sample, serial = 0, used = 0
        for round in 0..<16 {
            var order = card.sorted { $0.key < $1.key }.map(\.value)
            if dice.bool() { for _ in 0..<dice.int(1...3) where order.count > 4 { order.remove(at: dice.int(0...(order.count - 1))) } }
            for _ in 0..<dice.int(0...3) {
                serial += 1
                order.insert(.init(name: String(format: "DSCF%04d.JPG", 5000 + serial), date: String(format: "20261231T%02d%02d00", serial / 60, serial % 60), data: photo,
                                   thumbnail: miniature, width: 900, height: 600), at: 0)
            }
            card = Files(uniqueKeysWithValues: order.enumerated().map { (UInt32($0 + 1), $1) })
            r = await connect(card, "round \(round) of the memory")
            check(r.wrong == 0, "round \(round) of the memory: \(r)")
            used += r.known > 0 ? 1 : 0
        }
        check(used > 3 && used < 16, "the memory was used in \(used) of 16 rounds")
    }

    // a camera that gives one piece each time: it still ends
    do {
        var how = SimulatedCamera.Behaviour()
        how.hangsUpAfterPieces = 1
        let two = sample.filter { $0.value.name.hasSuffix("RAF") }
        let (cam, m) = await open(how, two)
        await m.copy(m.newOnes)
        check(m.phase == .ready && all(m) == expected(two.values), "a piece each time: \(m.phase), \(m.problem ?? ""), \(all(m).keys.sorted())")
        cam.shutDown()
    }

    // a camera that never gives any: it is not insisted on for ever, and nothing is left halfway
    do {
        var how = SimulatedCamera.Behaviour()
        how.hangsUpAfterPieces = 0
        let (cam, m) = await open(how, sample)
        let t0 = Date()
        await m.copy(m.newOnes)
        check(m.phase == .idle && m.problem == Tx.say(LinkError.closed) && all(m).isEmpty, "never a piece: \(m.phase), \(m.problem ?? ""), \(all(m).keys.sorted())")
        check(cam.visits <= 8 && -t0.timeIntervalSinceNow < 6, "never a piece: \(cam.visits) conversations")
        cam.shutDown()
    }

    // photos taken while it was away: every number on the card moves
    for (rest, limit) in [(0, 2), (3, 2), (3, 6)] {
        var how = SimulatedCamera.Behaviour()
        (how.hangsUpAfterPieces, how.hangsUpVisits, how.listsOldestFirst) = (limit, 1, rest == 3 && limit == 6)
        let (cam, m) = await open(how, sample)
        cam.change(later(sample, 3))
        let ids = m.rows.map(\.id), wanted = Array(ids.dropFirst(rest).prefix(6)), others = Set(ids.suffix(2))
        m.selection = Set(wanted).union(others)
        await m.copy(wanted)
        let names = wanted.map { sample[$0]! }
        check(all(m) == expected(names), "photos taken meanwhile: copied \(all(m).keys.sorted()), chosen \(names.map(\.name).sorted())")
        check(m.phase == .ready && m.rows.count == 15 && m.problem == nil, "photos taken meanwhile: \(m.phase), \(m.rows.count), \(m.problem ?? "")")
        let still = Set(m.rows.filter { m.selection.contains($0.id) }.compactMap { $0.item?.name })
        check(still == Set(others.map { sample[$0]!.name }), "photos taken meanwhile: chosen now \(still.sorted())")
        let listed = await until(5) { m.listed }
        check(listed && m.rows.prefix(3).allSatisfy { $0.item?.name.hasPrefix("DSCF99") == true && !$0.already }, "the new ones: \(m.rows.prefix(3).map { $0.item?.name ?? "" })")
        check(m.rows.allSatisfy { r in later(sample, 3)[r.id]?.name == r.item?.name }, "each photo under its number")
        cam.shutDown()
    }

    // another card, or one with photos deleted: nothing that was not chosen is copied, and it says so
    let renamed = Files(uniqueKeysWithValues: sample.map { h, f in
        (h, .init(name: f.name, date: "20250101T00\(String(format: "%02d", h))00", data: photo, thumbnail: miniature, width: 900, height: 600))
    })
    var fewer = later(sample, 2)
    fewer = Files(uniqueKeysWithValues: fewer.filter { $0.key != 6 && $0.key != 7 }.map { h, f in (h > 7 ? h - 2 : h, f) })
    // one photo in the middle is another one now, with the same number: only seen when its turn comes
    var swapped = sample
    swapped[4]!.date = String(sample[4]!.date.dropLast(2)) + "30"
    swapped[4]!.data = photo
    for (what, card) in [("another card", renamed), ("as many photos, but not the same", fewer), ("one photo is another", swapped)] {
        var how = SimulatedCamera.Behaviour()
        (how.hangsUpAfterPieces, how.hangsUpVisits) = (3, 1)
        let (cam, m) = await open(how, sample)
        cam.change(card)
        let wanted = m.rows.map(\.id)
        m.selection = Set(wanted)
        await m.copy(wanted)
        let good = expected(sample.values), got = all(m)
        check(got.allSatisfy { good[$0.key] == $0.value }, "\(what): it copies \(got.filter { good[$0.key] != $0.value }.keys.sorted())")
        check(m.phase == .ready && m.problem == Tx.t("e.changed"), "\(what): \(m.phase), \(m.problem ?? "")")
        let listed = await until(5) { m.listed }
        // of what was chosen and not copied, what is still on the card is chosen again
        let chosen = Set(m.rows.filter { m.selection.contains($0.id) }.compactMap { $0.item?.name })
        let known = Set(sample.values.map { "\($0.name) \($0.date)" })
        let there = card.values.filter { known.contains("\($0.name) \($0.date)") }.map(\.name)
        let want = Set(there).subtracting(got.keys)
        check(listed && chosen == want, "\(what): chosen \(chosen.sorted()), and it should be \(want.sorted())")
        cam.shutDown()
    }

    // another card while one chooses: what was chosen and is still there is chosen again
    do {
        let (cam, m) = await open(.init(), sample)
        m.selection = [1, 4, 7]
        cam.change(fewer)
        cam.leave()
        _ = await until(3) { m.returns == 1 && m.listed }
        let chosen = Set(m.rows.filter { m.selection.contains($0.id) }.compactMap { $0.item?.name }), there = Set(fewer.values.map(\.name))
        let want = Set([UInt32(1), 4, 7].map { sample[$0]!.name }).intersection(there)
        check(chosen == want && want.count == 2, "another card while choosing: \(chosen.sorted()), and it should be \(want.sorted())")
        check(m.phase == .ready && m.problem == Tx.t("e.changed"), "another card while choosing: \(m.phase), \(m.problem ?? "")")
        cam.shutDown()
    }

    // nothing under way: it goes to sleep while one chooses, and is away for a while
    do {
        let (cam, m) = await open(.init(), card)
        m.selection = [1, 40]
        cam.leave(for: 0.4)
        let away = await until(3) { if case .returning = m.phase { return true } else { return false } }
        let back = await until(5) { m.phase == .ready }
        check(away && back && m.selection == [1, 40] && m.problem == nil && m.rows.count == 4, "asleep while choosing: \(away), \(m.phase), \(m.selection), \(m.problem ?? "")")
        await m.copy(m.rows.map(\.id).filter(m.selection.contains))
        check(all(m) == expected([card[1]!, card[40]!]), "and then copies \(all(m).keys.sorted())")
        // the Mac has gone back to its own network: it waits without knocking
        var on = false
        m.onNetwork = { on }
        let before = cam.visits
        cam.leave()
        _ = await until(3) { m.phase == .returning(.connecting) }
        try? await Task.sleep(for: .milliseconds(400))
        check(cam.visits == before && m.phase == .returning(.connecting), "without the camera's network: \(cam.visits - before) visits, \(m.phase)")
        on = true
        let again = await until(5) { m.phase == .ready }
        check(again && cam.visits == before + 1, "with the network again: \(m.phase)")
        await m.disconnect()
        cam.shutDown()
    }

    // stopping while it waits; and a camera that does not come back
    for stops in [true, false] {
        var how = SimulatedCamera.Behaviour()
        how.hangsUpAfterPieces = 3
        let (cam, m) = await open(how, sample)
        m.patience = stops ? 30 : 0.5
        m.onNetwork = { false }
        let t0 = Date(), copying = Task { await m.copy(m.newOnes) }
        let away = await until(5) { m.phase == .returning(.connecting) }
        if stops { m.stop() }
        await copying.value
        check(away && m.phase == .idle && -t0.timeIntervalSinceNow < 4, "waiting, \(stops ? "stopped" : "in vain"): \(m.phase)")
        check(m.problem == Tx.say(stops ? LinkError.cancelled : LinkError.closed), "waiting, \(stops ? "stopped" : "in vain"): \(m.problem ?? "")")
        check(!all(m).keys.contains { $0.hasSuffix("part") } && !m.rows.isEmpty, "waiting, \(stops ? "stopped" : "in vain"): left \(all(m).keys.sorted())")
        // and one can connect again as if nothing had happened
        m.onNetwork = { true }
        await m.connect()
        check(m.phase == .ready, "after that, \(m.phase): \(m.problem ?? "")")
        cam.shutDown()
    }

    // random cuts and new photos: the copies are always the chosen ones
    var r = Rng(s: 28)
    for round in 0..<12 {
        var how = SimulatedCamera.Behaviour()
        (how.hangsUpAfterPieces, how.hangsUpVisits, how.cutsPieces) = (r.int(1...12), r.int(1...3), r.bool(3))
        (how.listsOldestFirst, how.waitsForOK) = (r.bool(), r.bool(4) ? 3 : 0)
        let (cam, m) = await open(how, sample), n = r.int(0...3)
        if n > 0 { cam.change(later(sample, n)) }
        let wanted = m.rows.map(\.id).filter { _ in r.bool() }
        await m.copy(wanted)
        check(all(m) == expected(wanted.map { sample[$0]! }) && m.phase == .ready && m.problem == nil,
              "round \(round) (\(how.hangsUpAfterPieces!) pieces, \(how.hangsUpVisits!) times, \(n) more): \(all(m).keys.sorted()) of \(wanted.map { sample[$0]!.name }.sorted()); \(m.problem ?? "")")
        check(cam.violations.isEmpty, "round \(round): \(cam.violations)")
        await m.disconnect()
        cam.shutDown()
    }
}
