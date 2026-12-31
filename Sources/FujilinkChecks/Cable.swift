// A camera on its cable, or a card in the Mac: everything on it is listed, also the RAF files; what is copied is what was chosen;
// it can be taken out in the middle and put back; and what had come over Wi-Fi does not come again.
import Foundation
@testable import FujilinkKit
import FujilinkUI

@MainActor
func cable() async {
    let photo = SampleCard.jpeg(900, 600, hue: 0.4), miniature = SampleCard.jpeg(160, 120, hue: 0.4)
    let sample = SampleCard.files(12).sorted { $0.key < $1.key }.map(\.value)
    func until(_ seconds: Double, _ what: () -> Bool) async -> Bool {
        let end = Date() + seconds
        while !what() { if end.timeIntervalSinceNow < 0 { return false }; try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }
    func file(_ name: String, _ date: String, _ data: [UInt8]) -> SimulatedCamera.File { .init(name: name, date: date, data: data, thumbnail: miniature, width: 900, height: 600) }
    func contents(_ u: URL) -> [String: Data] {
        let l = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []
        return Dictionary(uniqueKeysWithValues: l.map { ($0.lastPathComponent, (try? Data(contentsOf: $0)) ?? Data()) })
    }
    func expected(_ f: [SimulatedCamera.File]) -> [String: Data] { Dictionary(uniqueKeysWithValues: f.map { ($0.name, Data($0.data)) }) }
    let here = Connected(id: "1", name: "FUJITEST")
    /// Each card of the list is what there is the next time that the Mac looks: nil, nothing.
    func model(_ cards: [SimulatedCard?]) -> LinkModel {
        let m = LinkModel()
        (m.keepsSettings, m.logFolder, m.folder) = (false, nil, tmp.appendingPathComponent(UUID().uuidString))
        (m.patience, m.firstWait, m.wordEvery, m.onNetwork) = (10, 0.01, 0.02, { false })
        var n = 0
        m.openCard = { _, log in
            n += 1
            return cards[min(n, cards.count) - 1].map { CardSession($0, log: log) }
        }
        return m
    }

    // what may be opened: cards, and Fujifilm's cameras; not a telephone, nor another camera
    let card = "ICTransportTypeMassStorage", usb = "ICTransportTypeUSB"
    for (transport, vendor, yes) in [(card, 0, true), (card, 0x04CB, true), (usb, 0x04CB, true), (usb, 0x05AC, false), (card, 0x05AC, false), (usb, 0x04A9, false), (nil, 0, false)] as [(String?, Int, Bool)] {
        check(ConnectedDevices.isOne(transport: transport, vendor: vendor) == yes, "\(transport ?? "-") of \(vendor) should \(yes ? "" : "not ")be opened")
    }

    // the list: the newest first; of one second, the last number first; the RAF after its JPEG; nothing of other kinds, nor empty
    do {
        let c = SimulatedCard([file("DSCF0001.RAF", "20261201T100000", photo), file("DSCF0001.JPG", "20261201T100000", photo), file("DSCF0003.JPG", "20261201T100000", photo),
                               file("DSCF9999.JPG", "20261130T100000", photo), file("NOTES.TXT", "20261202T100000", photo), file("._DSCF0003.RAF", "20261202T100000", photo), file("DSCF0009.JPG", "20261209T100000", []),
                               file("x/../../DSCF7.JPG", "20261129T100000", photo), file("DSCF0002.MOV", "20261203T100000", SampleCard.film([1, 2, 3]))])
        let s = CardSession(c, log: SessionLog(folder: nil))
        try s.open { _ in }
        let names = try s.handles.map { try s.info($0).name }
        check(names == ["DSCF0002.MOV", "DSCF0003.JPG", "DSCF0001.JPG", "DSCF0001.RAF", "DSCF9999.JPG", "photo-6"], "the list of a card: \(names)")
        check(s.handles == [1, 2, 3, 4, 5, 6] && s.onTheCard == 6 && s.known(7) == nil && s.known(0) == nil, "the numbers of a card: \(s.handles)")
        check((try? s.info(77)) == nil, "a file that there is not")
    } catch { check(false, "the list of a card: \(error)") }

    // read from any byte on; and what had arrived has to be what the card has there
    do {
        let data = SampleCard.film((0..<9_000_000).map { UInt8(truncatingIfNeeded: $0 &* 7) }), c = SimulatedCard([file("DSCF0001.MOV", "20261201T100000", data)]), s = CardSession(c, log: SessionLog(folder: nil))
        try s.open { _ in }
        let i = try s.info(1)
        for had in [0, 1, 510, 511, 512, 4 << 20, data.count - 1, data.count] {
            var got = Data()
            try s.read(i, after: (had, Array(data[max(0, had - 511)..<had])), progress: { d, n in check(d <= n && n == data.count, "\(d) of \(n)") }) { got += $0 }
            check(got == Data(data[had...]), "from byte \(had): \(got.count) bytes, of \(data.count - had)")
        }
        for (had, tail) in [(1000, [UInt8](repeating: 1, count: 511)), (1000, []), (data.count + 1, Array(data.suffix(511)))] {
            check((try? s.read(i, after: (had, tail)) { _ in check(false, "it writes what does not follow") }) == nil, "a file that was not that one goes on, from \(had)")
        }
        // the number of a photo of another card, which here is another file
        let there = CardSession(SimulatedCard([file("DSCF0002.MOV", "20261201T100000", data)]), log: SessionLog(folder: nil))
        try there.open { _ in }
        check((try? s.read(there.info(1)) { _ in check(false, "it gives another file") }) == nil, "another card's file is read from this one")
        s.stop.raise()
        check((try? s.read(i) { _ in }) == nil, "it does not stop")
    } catch { check(false, "reading from the middle: \(error)") }

    // everything on it, byte by byte, RAFs and films too; and the second time, nothing
    do {
        let c = SimulatedCard(sample), m = model([c])
        await m.connect(.cable(here))
        check(m.phase == .ready && m.listed && m.rows.count == 12 && m.kept == 0, "a card is known at once: \(m.phase), \(m.told) of \(m.rows.count)")
        let seen = await until(10) { m.rows.allSatisfy { $0.thumbnail != nil } }
        check(seen, "the miniatures of a card: \(m.rows.filter { $0.thumbnail == nil }.count) missing")
        check(Set(m.rows.filter { $0.item?.orientation == 8 }.compactMap { $0.item?.name }) == Set(sample.filter { $0.orientation == 8 }.map(\.name)), "how the photos of a card were held")
        await m.copy(m.newOnes)
        check(contents(m.folder) == expected(sample) && m.phase == .ready && m.problem == nil && m.newOnes.isEmpty, "all of a card: \(contents(m.folder).keys.sorted()), \(m.problem ?? "")")
        let read = c.asked.count
        await m.copy(m.rows.map(\.id))
        check(c.asked.count == read, "what is on the Mac is read again from the card")
        await m.disconnect()
        check(m.phase == .idle && !m.rows.isEmpty, "a card is left")
        m.forget()
        check(m.rows.isEmpty, "back to the first page")
    }

    // taken out in the middle, and put back a while later: it goes on from where it was
    for bytes in [1, 500_000, 6_100_000, 11_000_000] {
        let first = SimulatedCard(sample, leavesAfter: bytes), second = SimulatedCard(sample), m = model([first, nil, nil, second])
        await m.connect(.cable(here))
        await m.copy(m.newOnes)
        check(contents(m.folder) == expected(sample) && m.phase == .ready && m.returns == 1, "taken out after \(bytes): \(m.phase), \(m.returns), \(contents(m.folder).keys.sorted()), \(m.problem ?? "")")
        let size = sample.reduce(0) { $0 + $1.data.count }
        check(first.given + second.given <= size + CardSession.piece + 511, "taken out after \(bytes): \(first.given + second.given) bytes read for \(size)")
    }

    // taken out while choosing, and it does not come back, or the person does not wait
    do {
        let m = model([SimulatedCard(sample, leavesAfter: 0)])
        await m.connect(.cable(here))
        check(m.phase == .idle && m.problem == Tx.t("e.unplugged"), "a card that is no longer there: \(m.phase), \(m.problem ?? "")")
        let gone = model([nil])
        await gone.connect(.cable(here))
        check(gone.phase == .idle && gone.problem == Tx.t("e.unplugged"), "nothing connected: \(gone.phase), \(gone.problem ?? "")")
        let one = SimulatedCard(sample, leavesAfter: 1000), waits = model([one, nil])
        await waits.connect(.cable(here))
        let copy = Task { await waits.copy(waits.newOnes) }
        _ = await until(5) { if case .returning = waits.phase { return true } else { return false } }
        waits.stop()
        await copy.value
        check(waits.phase == .idle && contents(waits.folder).keys.allSatisfy { !$0.hasSuffix("part") }, "a card that is not waited for: \(waits.phase), \(contents(waits.folder).keys)")
    }

    // taken out while nobody does anything: it is noticed, and what was chosen is still chosen when it is back
    do {
        let one = SimulatedCard(sample), m = model([one, nil, SimulatedCard(sample)])
        await m.connect(.cable(here))
        _ = await until(10) { m.rows.allSatisfy { $0.thumbnail != nil } }
        m.selection = [2, 5]
        one.takeOut()
        let noticed = await until(5) { if case .returning = m.phase { return true } else { return m.returns == 1 } }, back = await until(5) { m.phase == .ready && m.returns == 1 }
        check(noticed && back && m.selection == [2, 5] && m.rows.count == 12, "taken out while choosing: \(noticed), \(back), \(m.phase), \(m.selection)")
        await m.disconnect()
    }

    // another card in its place: nothing of it is copied by itself
    do {
        let other = [file("DSCF0002.JPG", "20261001T100000", photo), file("DSCF0001.JPG", "20261001T090000", photo)] + sample.suffix(3)
        let m = model([SimulatedCard(sample, leavesAfter: 700_000), SimulatedCard(other)])
        await m.connect(.cable(here))
        await m.copy(m.newOnes)
        let mine = expected(sample)
        check(m.phase == .ready && m.problem == Tx.t("e.changed") && contents(m.folder).allSatisfy { mine[$0.key] == $0.value }, "another card: \(m.phase), \(contents(m.folder).keys.sorted())")
        let again = await until(5) { m.rows.allSatisfy { $0.thumbnail != nil } }
        let chosen = Set(m.rows.filter { m.selection.contains($0.id) }.compactMap { $0.item?.name })
        check(again && chosen.isSubset(of: Set(sample.suffix(3).map(\.name))) && !chosen.isEmpty, "another card: chosen again \(chosen)")
    }

    // a file that cannot be read does not keep the others
    do {
        let bad = sample[3].name, m = model([SimulatedCard(sample, broken: [bad])])
        await m.connect(.cable(here))
        await m.copy(m.newOnes)
        check(contents(m.folder) == expected(sample.filter { $0.name != bad }) && m.result.contains { $0.contains(bad) }, "a file that cannot be read: \(m.result)")
    }

    // The same photo by two ways is one. Over Wi-Fi its time is UTC; on the card, the camera's clock, to the even second.
    for hours in [0.0, 1, 2, -5, 5.75] {
        let small = sample.filter { !$0.name.hasSuffix("MOV") }.enumerated().map { n, f in
            var g = f
            g.date = f.date.dropLast(2) + String(format: "%02d", n * 7 % 60)  // even and odd seconds
            return g
        }
        func clock(_ f: SimulatedCamera.File) -> SimulatedCamera.File {
            let t = Item.date(f.date)!.timeIntervalSince1970 + hours * 3600, out = DateFormatter()
            (out.locale, out.timeZone, out.dateFormat) = (Locale(identifier: "en_US_POSIX"), TimeZone(identifier: "UTC"), "yyyyMMdd'T'HHmmss")
            var g = f
            g.date = out.string(from: Date(timeIntervalSince1970: (t / 2).rounded(.down) * 2))
            return g
        }
        let byCable = model([SimulatedCard(small.map(clock))])
        let cam = SimulatedCamera(files: Dictionary(uniqueKeysWithValues: small.enumerated().map { (UInt32($0 + 1), $1) }))!
        (byCable.settings.host, byCable.settings.port, byCable.settings.settle, byCable.settings.pollEvery) = ("127.0.0.1", cam.port, 0, 0.01)
        await byCable.connect()
        _ = await until(10) { byCable.listed }
        await byCable.copy(Array(byCable.newOnes.prefix(6)))
        await byCable.disconnect()
        await byCable.connect(.cable(here))
        check(byCable.newOnes.count == small.count - 6, "\(hours) hours: after six over Wi-Fi, \(byCable.newOnes.count) new on the card, of \(small.count)")
        await byCable.copy(byCable.newOnes)
        check(contents(byCable.folder) == expected(small), "\(hours) hours: \(contents(byCable.folder).keys.sorted())")
        await byCable.disconnect()
        await byCable.connect()
        _ = await until(10) { byCable.listed }
        check(byCable.listed && byCable.newOnes.isEmpty, "\(hours) hours: over Wi-Fi, \(byCable.newOnes.count) new after the card")
        await byCable.disconnect()
        cam.shutDown()
    }
    // A film's time is its beginning over Wi-Fi and its end on the card: it is one with the same length, and another with one byte more
    for (apart, extra, same) in [(8.0, 0, true), (1800, 0, true), (8, 1, false), (172_800, 0, false)] {
        for wifiFirst in [true, false] {
            let bytes = SampleCard.film((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 5) }), other = SampleCard.film((0..<200_000 + extra).map { UInt8(truncatingIfNeeded: $0 &* 5) })
            let out = DateFormatter()
            (out.locale, out.timeZone, out.dateFormat) = (Locale(identifier: "en_US_POSIX"), TimeZone(identifier: "UTC"), "yyyyMMdd'T'HHmmss")
            let end = out.string(from: Item.date("20261201T100001")!.addingTimeInterval(apart))
            let m = model([SimulatedCard([file("DSCF0001.MOV", end, other)])]), cam = SimulatedCamera(files: [1: file("DSCF0001.MOV", "20261201T100001", bytes)])!
            (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", cam.port, 0, 0.01)
            for wifi in [wifiFirst, !wifiFirst] {
                if wifi { await m.connect() } else { await m.connect(.cable(here)) }
                _ = await until(10) { m.listed }
                await m.copy(m.rows.map(\.id))
                await m.disconnect()
            }
            check(contents(m.folder).count == (same ? 1 : 2), "a film \(apart) s apart, \(extra) bytes longer, \(wifiFirst ? "Wi-Fi" : "card") first: \(contents(m.folder).keys.sorted())")
            cam.shutDown()
        }
    }
    // and another photo with its name is not: the numbers begin again every 9999
    do {
        let old = file("DSCF0001.JPG", "20250101T100000", photo), new = file("DSCF0001.JPG", "20261201T100000", SampleCard.jpeg(900, 600, hue: 0.9)), m = model([SimulatedCard([old, new])])
        await m.connect(.cable(here))
        await m.copy(m.newOnes)
        check(contents(m.folder) == ["DSCF0001.JPG": Data(new.data), "DSCF0001_2025-01-01.JPG": Data(old.data)] , "two photos with one name: \(contents(m.folder).keys.sorted())")
    }

    // At random: any lengths, taken out any number of times. What is copied is whole, and what is not is said. A file is only left
    // out when the card goes three times in a row without giving anything of it.
    var dice = Rng(s: 2812)
    let noise = dice.bytes(9_100_000)
    for round in 0..<12 {
        let n = dice.int(1...9)
        let some = (0..<n).map { k in
            file(String(format: "DSCF%04d.MOV", k), String(format: "202612%02dT101010", 1 + k), SampleCard.film(Array(noise[k..<(k + dice.int(0...9_000_000))])))
        }
        let outs = (0..<dice.int(0...4)).map { _ in SimulatedCard(some, leavesAfter: dice.int(1...8_000_000)) }
        let m = model(outs + [SimulatedCard(some)])
        await m.connect(.cable(here))
        await m.copy(m.newOnes)
        let left = some.filter { f in m.result.contains { $0.contains(f.name) } }
        check(contents(m.folder) == expected(some.filter { f in !left.contains { $0.name == f.name } }) && m.phase == .ready && (left.isEmpty || outs.count >= 3), "round \(round): \(n) files, \(outs.count) times out: \(m.phase), \(contents(m.folder).keys.sorted()), \(m.problem ?? "")")
    }
}
