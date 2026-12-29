// Where each photo was taken, from the track of a telephone or a watch: what a track says of each moment, and that noting it on a photo
// changes nothing else of it. With made-up photos that have, after the miniature, the same empty room as the camera's.
import Foundation
@testable import FujilinkKit
import FujilinkUI

private typealias P = Track.Point
/// Of its own: those of main.swift do not exist yet when only this part is run.
private let shotOfOurs = SampleCard.jpeg(300, 200, hue: 0.3)
private func item(_ n: String, _ size: Int) -> Item { Item(handle: 1, file: CardFile(name: n, size: size, date: at(0), pixels: (300, 200))) }
private func at(_ s: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_798_000_000 + s) }

/// A photo as the camera leaves it: its notes take all the room that they can, and what is not used has a pattern.
private func asTheCamera(_ photo: [UInt8], little: Bool = true, zone: String? = "+01:00", gps: [UInt8]? = nil, odd: Bool = false, wrong: Int? = nil, free: Int = 3000) -> [UInt8] {
    func n(_ v: Int, _ k: Int) -> [UInt8] { let b = (0..<k).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }; return little ? b : b.reversed() }
    func line(_ t: Int, _ kind: Int, _ c: Int, _ v: [UInt8]) -> [UInt8] { n(t, 2) + n(kind, 2) + n(c, 4) + v + [UInt8](repeating: 0, count: 4 - v.count) }
    // with their types written: Swift 6.1, GitHub's, gives up on working them out
    let time: [UInt8] = Array("2026:12:22 17:14:29".utf8) + [0]
    let maker: [UInt8] = (0..<300).map { (i: Int) -> UInt8 in UInt8(i * 7 & 255) }
    let mini: [UInt8] = (0..<(odd ? 401 : 400)).map { (i: Int) -> UInt8 in UInt8(i * 13 & 255) }
    // the directories go first, then what does not fit in their lines
    let k0 = gps == nil ? 3 : 4, k1 = zone == nil ? 2 : 3
    let exif = 8 + 6 + 12 * k0, second = exif + 6 + 12 * k1, extra = second + 6 + 24 + (gps?.count ?? 0)
    let where_ = second + 30, times = extra, zones = times + 20, makers = zones + 8, minis = makers + maker.count
    var t: [UInt8] = (little ? [0x49, 0x49] : [0x4D, 0x4D]) + n(42, 2) + n(8, 4)
    t += n(k0, 2) + line(0x112, 3, 1, n(1, 2)) + line(0x132, 2, 20, n(times, 4)) + line(0x8769, 4, 1, n(exif, 4))
    if gps != nil { t += line(0x8825, 4, 1, n(where_, 4)) }
    t += n(second, 4)
    t += n(k1, 2) + line(0x9003, 2, 20, n(times, 4)) + (zone == nil ? [] : line(0x9011, 2, 7, n(zones, 4))) + line(0x927C, 7, maker.count, n(makers, 4)) + n(0, 4)
    t += n(2, 2) + line(0x201, 4, 1, n(minis, 4)) + line(0x202, 4, 1, n(mini.count, 4)) + n(0, 4) + (gps ?? [])
    t += time + Array((zone ?? "").utf8) + [UInt8](repeating: 0, count: 8 - (zone?.count ?? 0)) + maker + mini
    var room: [UInt8] = (0..<free).map { (i: Int) -> UInt8 in
        let pair = i / 2 % 128, half = i % 2 * 128
        return UInt8(pair + half)
    }
    if let w = wrong { room[w] ^= 1 }
    t += room
    let long = t.count + 8
    var all: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE1, UInt8(long >> 8), UInt8(long & 255)]
    all += Array("Exif".utf8) + [0, 0]
    all += t
    all += photo.dropFirst(2)
    return all
}

func locatingCore() {
    // MARK: what a track says
    func gpx(_ points: String, _ root: String = "gpx") -> Data { Data("<?xml version=\"1.0\"?><\(root) xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>a &amp; b</name><trkseg>\(points)</trkseg></trk></\(root)>".utf8) }
    let good = gpx("""
    <trkpt lat="40.5" lon="-3.7"><ele>650.5</ele><time>2026-12-22T16:14:29Z</time></trkpt>
    <trkpt lon="-3.6" lat="40.6"><time> 2026-12-22T17:15:29.500+01:00 </time><extensions><x:hr xmlns:x="x">90</x:hr></extensions></trkpt>
    <trkpt lat="91" lon="0"><time>2026-12-22T16:16:29Z</time></trkpt><trkpt lat="40" lon="nan"><time>2026-12-22T16:16:29Z</time></trkpt>
    <trkpt lat="40" lon="-3"><ele>1</ele></trkpt>
    """)
    let t0 = ISO8601DateFormatter().date(from: "2026-12-22T16:14:29Z")!
    check((try? Track(gpx: good))?.points == [P(time: t0, latitude: 40.5, longitude: -3.7, height: 650.5), P(time: t0 + 60.5, latitude: 40.6, longitude: -3.6, height: nil)],
          "a track is read as \(String(describing: try? Track(gpx: good)))")
    for (what, d, e) in [("without times", gpx("<trkpt lat=\"1\" lon=\"2\"/>"), Track.Problem.noTimes), ("empty", gpx(""), .noTimes), ("another kind", gpx("", "kml"), .unreadable),
                         ("cut", good.prefix(300), .unreadable), ("nothing", Data(), .unreadable), ("a photo", Data(shotOfOurs), .unreadable)] {
        do { _ = try Track(gpx: Data(d)); check(false, "a track \(what) is read") } catch { check(error as? Track.Problem == e, "a track \(what): \(error)") }
    }
    let far = P(time: at(1000), latitude: 41, longitude: -3, height: 900)
    let track = Track([P(time: at(200), latitude: 40.002, longitude: -3.002, height: 700), P(time: at(0), latitude: 40, longitude: -3, height: 600), far,
                       P(time: at(9000), latitude: 41.001, longitude: -3, height: nil)])
    check(track.place(at: at(50)).map { abs($0.latitude - 40.0005) < 1e-9 && abs($0.longitude + 3.0005) < 1e-9 && $0.height == 625 && $0.time == at(50) } ?? false, "between two: \(String(describing: track.place(at: at(50))))")
    for (t, y) in [(0.0, 40.0), (200, 40.002), (-120, 40), (320, 40.002), (880, 41), (1000, 41), (5000, 41.0005), (9120, 41.001)] {
        check(track.place(at: at(t)).map { abs($0.latitude - y) < 1e-9 && $0.time == at(t) } ?? false, "at \(t): \(String(describing: track.place(at: at(t))))")
    }
    for t in [-121.0, 321, 600, 879, 9121] { check(track.place(at: at(t)) == nil, "at \(t) nobody knows where, and it says \(String(describing: track.place(at: at(t))))") }
    check(Track([]).place(at: at(0)) == nil && Track([far, far]).place(at: at(1000))?.latitude == 41, "without points, or with two at once")
    let line = Track([P(time: at(0), latitude: 0, longitude: 179.9, height: nil), P(time: at(100), latitude: 0, longitude: -179.9, height: nil)])
    for (t, x) in [(25.0, 179.95), (75, -179.95)] { check(line.place(at: at(t)).map { abs($0.longitude - x) < 1e-9 } ?? false, "across the line: \(String(describing: line.place(at: at(t))))") }
    // whatever the track, the place is between its two neighbours, and looking for it in halves gives the same as looking at all of them
    for _ in 0..<300 {
        let some = (0..<Int.random(in: 1...30)).map { _ in P(time: at(Double(Int.random(in: 0...2000))), latitude: .random(in: -60...60), longitude: .random(in: -170...170), height: nil) }
        let t = at(Double.random(in: -200...2200)), k = Track(some), got = k.place(at: t)
        let before = k.points.last { $0.time < t }, after = k.points.first { $0.time >= t }
        let near = k.points.map { abs($0.time.timeIntervalSince(t)) }.min()!
        let sure = near <= 120 || (before != nil && after != nil && after!.time.timeIntervalSince(before!.time) <= 300)
        check((got != nil) == sure, "\(near) s from the nearest: \(String(describing: got))")
        if let g = got, let a = before, let b = after { check(g.latitude >= min(a.latitude, b.latitude) - 1e-9 && g.latitude <= max(a.latitude, b.latitude) + 1e-9, "outside its neighbours") }
    }

    // MARK: what it changes in a photo
    let dir = tmp.appendingPathComponent("places"), madrid = P(time: t0, latitude: 40.416775, longitude: -3.70379, height: 657.25)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    func put(_ n: String, _ b: [UInt8], ours: Bool = true) -> URL {
        let u = dir.appendingPathComponent(n)
        try! Data(b).write(to: u)
        if ours { Copier.note(u, item(n, b.count)) }
        try! FileManager.default.setAttributes([.modificationDate: at(0)], ofItemAtPath: u.path)
        return u
    }
    let here = Track([madrid]), none = asTheCamera(shotOfOurs)
    for (y, x, h) in [(40.416775, -3.70379, 657.25 as Double?), (-33.856784, 151.215297, nil), (-0.00001, -0.00001, -12.5), (0, 0, 0), (89.99999, 179.99999, 8848), (-54.8, -68.3, 1)] {
        for little in [true, false] { for odd in [true, false] {
            let was = asTheCamera(shotOfOurs, little: little, odd: odd), u = put("a.jpg", was), p = P(time: t0, latitude: y, longitude: x, height: h)
            check(Places.location(u) == nil && Places.add(Track([p]), to: u) == .noted, "\(y), \(x): it is not noted")
            let now = [UInt8](try! Data(contentsOf: u)), r = Places.room(was)!, end = r.notes + r.free.lowerBound
            check(Places.location(u).map { abs($0.latitude - y) < 3e-6 && abs($0.longitude - x) < 3e-6 } ?? false, "\(y), \(x) is read as \(String(describing: Places.location(u)))")
            // macOS reads the seconds with two decimals; what is written has four
            let s = Int((abs(y) * 3600 * 10_000).rounded()) % 600_000, four = (0..<4).map { UInt8(truncatingIfNeeded: s >> (8 * (little ? $0 : 3 - $0))) } + (little ? [0x10, 0x27, 0, 0] : [0, 0, 0x27, 0x10])
            check(now[end...].indices.contains { now[$0...].starts(with: four) }, "the seconds of \(y) are not there")
            // of all the photo, the four bytes that say where the notes begin, and the empty room
            let room = end..<(r.notes + r.free.upperBound), changed = now.indices.filter { $0 < was.count && now[$0] != was[$0] }
            check(now.count == was.count && changed.allSatisfy { room.contains($0) || ((r.notes + 4)..<(r.notes + 8)).contains($0) } && end % 2 == r.notes % 2, "\(y), \(x) changes something else")
            let dated = (try! FileManager.default.attributesOfItem(atPath: u.path))[.modificationDate] as? Date
            check(dated == at(0) && Copier.isOurs(u) && FileCheck.taken(u)?.moment == t0 && FileCheck.problem(u, named: "a.jpg") == nil, "\(y), \(x): its date, its mark or its photo")
            check(Places.add(Track([p]), to: u) == .hadOne && [UInt8](try! Data(contentsOf: u)) == now, "twice is not the same as once")
        } }
    }
    // a directory for the place that the camera left empty is not a place
    let version: [UInt8] = [1, 0, 0, 0, 1, 0, 4, 0, 0, 0, 2, 3, 0, 0, 0, 0, 0, 0]
    let empty = put("empty.jpg", asTheCamera(shotOfOurs, gps: version))
    check(Places.add(here, to: empty) == .noted && Places.location(empty) != nil, "with an empty place")
    // if the photo does not say then where it was, everything goes back
    let back = put("back.jpg", none)
    check(!Places.write(madrid, in: back, Places.room(back)!, reads: { _ in nil }) && [UInt8](try! Data(contentsOf: back)) == none, "it does not go back")

    // where there is no empty room, nothing of the photo is touched: beside it
    for (n, b) in [("full.jpg", asTheCamera(shotOfOurs, free: 0)), ("other.jpg", asTheCamera(shotOfOurs, wrong: 7)), ("last.jpg", asTheCamera(shotOfOurs, wrong: 2999)),
                   ("apple.jpg", SampleCard.jpeg(300, 200, hue: 0.3, taken: ("2026:12:22 17:14:29", "+01:00"))), ("tight.jpg", asTheCamera(shotOfOurs, free: 100))] {
        let u = put(n, b), note = u.deletingPathExtension().appendingPathExtension("xmp"), did = Places.add(here, to: u)
        check(did == .beside && [UInt8](try! Data(contentsOf: u)) == b, "\(n): \(did)")
        do {
            let s = (try? String(contentsOf: note, encoding: .utf8)) ?? ""
            check(s.contains("GPSLatitude=\"40,25.006500N\"") && s.contains("GPSLongitude=\"3,42.227400W\"") && s.contains("GPSAltitude=\"65725/100\"") && XMLParser(data: Data(s.utf8)).parse(), "\(n): \(s)")
            check(Places.add(here, to: u) == .hadOne && (try? String(contentsOf: note, encoding: .utf8)) == s, "\(n), again")
        }
    }
    // a folder: only what Fujilink has copied, and what each one gets
    let folder = dir.appendingPathComponent("folder")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let raw = SampleCard.raf(preview: asTheCamera(shotOfOurs), sensor: [1, 2, 3])
    let all: [(String, [UInt8], Bool)] = [("folder/1.JPG", none, true), ("folder/2.RAF", raw, true), ("folder/3.JPG", none, false), ("folder/4.JPG", shotOfOurs, true), ("folder/5.MOV", none, true),
                                          ("folder/6.JPG", asTheCamera(shotOfOurs, zone: "+09:00"), true), ("folder/7.RAF", raw, true)]
    let files = all.map { put($0.0, $0.1, ours: $0.2) }
    try! Data("theirs".utf8).write(to: folder.appendingPathComponent("7.xmp"))
    var told: [Int] = []
    let tally = Places.add(here, to: folder, log: SessionLog(folder: nil), stop: Stop()) { i, n in told.append(i * 10 + n) }
    var want = Places.Tally()
    (want.noted, want.beside, want.hadOne, want.away, want.undated) = (1, 1, 1, 1, 1)
    check(tally == want && told == [5, 15, 25, 35, 45], "a folder: \(tally), \(told)")
    for (u, f) in zip(files, all).dropFirst() { check([UInt8](try! Data(contentsOf: u)) == f.1, "\(f.0) is not what it was") }
    check((try? String(contentsOf: folder.appendingPathComponent("7.xmp"), encoding: .utf8)) == "theirs", "it writes over another program's notes")
    let stop = Stop()
    stop.raise()
    check(Places.add(here, to: folder, log: SessionLog(folder: nil), stop: stop) == Places.Tally(), "it does not stop")

    // and with what is not a photo, or is a broken one, nothing happens
    for i in 0..<3000 {
        var b = i % 2 == 0 ? none : asTheCamera(shotOfOurs, little: false, gps: version.reversed())
        for _ in 0..<Int.random(in: 1...6) { b[Int.random(in: 2..<900)] = [0, 0xFF, 1, .random(in: 0...255)].randomElement()! }
        if i % 5 == 0 { b = Array(b.prefix(Int.random(in: 0..<1500))) }
        if let r = Places.room(b) { check(r.notes + r.free.upperBound <= b.count && r.free.lowerBound <= r.free.upperBound, "a room outside the photo") }
    }
    check(Places.room(none) != nil && Places.room([]) == nil && Places.room(shotOfOurs).map { $0.free.isEmpty } ?? true, "the room of an ordinary one")
}

@MainActor
func locating() async {
    let m = LinkModel(), folder = tmp.appendingPathComponent(UUID().uuidString)
    (m.keepsSettings, m.logFolder, m.folder) = (false, nil, folder)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = asTheCamera(shotOfOurs), u = folder.appendingPathComponent("DSCF0001.JPG"), gpx = folder.appendingPathComponent("walk.gpx")
    try! Data(b).write(to: u)
    Copier.note(u, item("DSCF0001.JPG", b.count))
    try! Data("<gpx><trk><trkseg><trkpt lat=\"40\" lon=\"-3\"><time>2026-12-22T16:14:00Z</time></trkpt></trkseg></trk></gpx>".utf8).write(to: gpx)
    await m.addPlaces(gpx)
    check(m.result == [String(format: Tx.t("places.noted"), 1)] && m.problem == nil && m.placing == nil && Places.location(u) != nil, "from the window: \(m.result), \(m.problem ?? "")")
    await m.addPlaces(gpx)
    check(m.result == [String(format: Tx.t("places.had"), 1)], "again: \(m.result)")
    await m.addPlaces(u)
    check(m.result.isEmpty && m.problem == Tx.t("e.track"), "a photo is not a track: \(m.result), \(m.problem ?? "")")
    try! FileManager.default.removeItem(at: folder)
}
