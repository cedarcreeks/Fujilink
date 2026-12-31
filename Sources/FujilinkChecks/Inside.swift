// What a RAF and a film tell of themselves: the miniature that macOS does not give by cable, and how long a film lasts. With
// made-up files whose numbers are known, with the same ones broken, and with real ones if there are any (FUJILINK_REAL=folder).
import Foundation
@testable import FujilinkKit
@testable import FujilinkUI

private func be(_ v: Int, _ n: Int = 4) -> [UInt8] { (0..<n).reversed().map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) } }
private func box(_ k: String, _ d: [UInt8]) -> [UInt8] { be(d.count + 8) + Array(k.utf8) + d }

/// The details that a camera writes in a JPEG, with a miniature inside. `small`: the numbers with the last byte first.
func details(_ miniature: [UInt8], orientation: Int, width: Int, height: Int, small: Bool) -> [UInt8] {
    func n(_ v: Int, _ c: Int) -> [UInt8] { small ? be(v, c).reversed() : be(v, c) }
    func tag(_ t: Int, _ type: Int, _ v: Int) -> [UInt8] { Wire.join(n(t, 2), n(type, 2), n(1, 4), type == 3 ? n(v, 2) : n(v, 4), type == 3 ? [0, 0] : []) }
    let main = 8, inner = main + 2 + 24 + 4, second = inner + 2 + 24 + 4, at = second + 2 + 24 + 4
    let t = Wire.join(Array((small ? "II" : "MM").utf8), n(42, 2), n(main, 4),
                      n(2, 2), tag(0x0112, 3, orientation), tag(0x8769, 4, inner), n(second, 4),
                      n(2, 2), tag(0xA002, 4, width), tag(0xA003, 3, height), n(0, 4),
                      n(2, 2), tag(0x0201, 4, at), tag(0x0202, 4, miniature.count), n(0, 4), miniature)
    return Wire.join([0xFF, 0xD8, 0xFF, 0xE1], be(t.count + 8, 2), Array("Exif".utf8), [0, 0], t, [0xFF, 0xDB, 0, 4, 1, 2, 0xFF, 0xD9])
}

func filmInside(_ miniature: [UInt8]?, scale: Int, lasts: Int, long: Bool = false, last: Bool = false, data: Int = 100_000) -> [UInt8] {
    let n = long ? 8 : 4, z = [UInt8](repeating: 0, count: 80)
    let mvhd = box("mvhd", Wire.join([long ? 1 : 0, 0, 0, 0], be(0, n), be(0, n), be(scale), be(lasts, n), z))
    func track(_ w: Int, _ h: Int) -> [UInt8] {
        let head = Wire.join([long ? 1 : 0, 0, 0, 0], [UInt8](repeating: 0, count: long ? 84 : 72), be(w << 16), be(h << 16))
        return box("trak", box("tkhd", head) + box("mdia", [UInt8](repeating: 5, count: 9000)))
    }
    func own(_ m: [UInt8]) -> [UInt8] { box("udta", Wire.join(box("free", [1, 2]), box("MVTG", Wire.join(be(0x28DB), Array("MVTG".utf8), be(0, 8), m)), be(0))) }
    let moov = box("moov", Wire.join(mvhd, track(0, 0), track(3840, 2160), miniature.map(own) ?? [])), mdat = box("mdat", [UInt8](repeating: 0x55, count: data))
    return box("ftyp", Array("qt  ".utf8)) + (last ? mdat + moov : moov + mdat)
}

@MainActor
func inside() async {
    let mini = SampleCard.jpeg(160, 120, hue: 0.3)
    func look(_ d: [UInt8], _ film: Bool) -> (Inside?, readings: Int, bytes: Int) {
        var n = 0, total = 0
        let p = Inside.Pages(size: d.count) { from, count in
            check(from % 512 == 0 && from >= 0 && count > 0 && from + count <= d.count, "a piece from \(from), \(count) bytes of \(d.count)")
            (n, total) = (n + 1, total + count)
            return Data(d[from..<from + count])
        }
        return ((try? film ? Inside.film(p) : Inside.raf(p)) ?? nil, n, total)
    }

    // RAF: the miniature, how it was held and the photo's shape, in both orders of bytes
    var raws: [[UInt8]] = []
    for (small, way) in [(true, 1), (false, 8), (true, 6)] {
        let d = SampleCard.raf(preview: details(mini, orientation: way, width: 6240, height: 4160, small: small), sensor: [UInt8](repeating: 7, count: 300_000)), r = look(d, false)
        raws.append(d)
        check(r.0 == Inside(miniature: Data(mini), orientation: way, shape: 1.5, seconds: nil), "inside a RAF: \(String(describing: r.0?.orientation)), \(String(describing: r.0?.shape)), \(r.0?.miniature?.count ?? 0) bytes")
        check(r.bytes < 80_000 && r.readings <= 2, "for a miniature, \(r.bytes) bytes in \(r.readings) readings")
    }
    // films: `moov` before and after the images, with times of four and of eight bytes
    var films: [[UInt8]] = []
    for (long, last) in [(false, false), (false, true), (true, false), (true, true)] {
        let d = filmInside(mini, scale: 30_000, lasts: 210_210, long: long, last: last), r = look(d, true)
        films.append(d)
        check(r.0?.seconds == 7.007 && r.0?.shape == 3840.0 / 2160 && r.0?.miniature == Data(mini), "inside a film: \(String(describing: r.0?.seconds)) s, \(String(describing: r.0?.shape))")
        check(r.readings <= 12 && r.bytes < 80_000, "for a film, \(r.bytes) bytes in \(r.readings) readings")
    }
    check(look(filmInside(nil, scale: 600, lasts: 0xFFFF_FFFF), true).0?.seconds == nil, "a film that does not know how long it lasts")
    check(look(filmInside(nil, scale: 0, lasts: 5), true).0?.seconds == nil, "a film without a scale")
    let bare = look(filmInside(nil, scale: 600, lasts: 1200), true).0
    check(bare?.seconds == 2 && bare?.miniature == nil, "a film of another maker, without a miniature")

    // broken on purpose: cut anywhere, or with any byte changed, it ends and does not read outside the file (`look` checks it)
    var seed: UInt64 = 20_261_231
    func dice(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
    for (film, all) in [(false, raws), (true, films)] {
        for d in all {
            for _ in 0..<400 {
                var e = Array(d.prefix(dice(d.count + 1)))
                if dice(2) == 0 { e = d }
                for _ in 0..<dice(6) where !e.isEmpty { e[dice(2) == 0 ? dice(min(e.count, 400)) : dice(e.count)] = [0, 0xFF, 0x7F, 0x80, UInt8(dice(256))][dice(5)] }
                let r = look(e, film)
                check(r.readings <= 420, "\(r.readings) readings of a broken file")
            }
        }
    }

    // on a card: what the cell shows, and the way it is asked for
    do {
        let c = SimulatedCard([.init(name: "DSCF0002.MOV", date: "20261201T100001", data: films[1], thumbnail: [], width: 0, height: 0),
                               .init(name: "DSCF0001.RAF", date: "20261201T100000", data: raws[1], thumbnail: [], width: 0, height: 0),
                               .init(name: "DSCF0000.JPG", date: "20261201T095959", data: mini, thumbnail: mini, width: 160, height: 120)])
        let s = CardSession(c, log: SessionLog(folder: nil))
        var steps: [CameraSession.Step] = []
        try s.open { steps.append($0) }
        check(steps == [.openingGallery, .listing(50), .ready], "the steps of a card: \(steps)")
        let film = try s.glance(1), raw = try s.glance(2), photo = try s.glance(3)
        check(film.thumbnail == Data(mini) && film.item.lasts == "0:07" && s.known(1)?.seconds == 7.007, "a film on a card: \(film.item.lasts ?? "no time")")
        check(raw.thumbnail == Data(mini) && raw.item.orientation == 8 && raw.item.lasts == nil, "a RAF on a card")
        check(photo.thumbnail == Data(mini) && photo.item.lasts == nil && !c.asked.contains { $0.hasPrefix("DSCF0000") }, "a photo's file is not read for its miniature: \(c.asked)")
        // 160 × 120 with black bars: of a film 16:9 remain 90 rows; of a photo 3:2 held on its side, 107, upright
        let (f, r) = (film.thumbnail.flatMap { Miniature.upright($0, of: film.item) }, raw.thumbnail.flatMap { Miniature.upright($0, of: raw.item) })
        check(f?.width == 160 && f?.height == 90 && r?.width == 107 && r?.height == 160, "without bars: \(f?.width ?? 0)×\(f?.height ?? 0), \(r?.width ?? 0)×\(r?.height ?? 0)")
        // one that cannot be read is without a miniature, and the rest go on; a card taken out is told
        let bad = CardSession(SimulatedCard([.init(name: "DSCF0002.MOV", date: "20261201T100001", data: films[0], thumbnail: [], width: 0, height: 0)], broken: ["DSCF0002.MOV"]), log: SessionLog(folder: nil))
        try bad.open { _ in }
        check(try bad.glance(1).thumbnail == nil, "a film that cannot be read")
        c.takeOut()
        do { _ = try s.glance(1); check(false, "a miniature of a card that is not there") } catch LinkError.unplugged {} catch { check(false, "a card taken out: \(error)") }
    } catch { check(false, "miniatures of a card: \(error)") }
    func lasts(_ s: Double?) -> String? { var i = Item(handle: 1, file: CardFile(name: "A.MOV", size: 1, date: nil, pixels: (0, 0))); i.seconds = s; return i.lasts }
    for (s, t) in [(nil, nil), (0, nil), (0.2, "0:01"), (7.007, "0:07"), (59.6, "1:00"), (3599.4, "59:59"), (3723, "1:02:03"), (.infinity, nil), (1e12, nil)] as [(Double?, String?)] { check(lasts(s) == t, "\(s ?? -1) s: \(lasts(s) ?? "nothing")") }

    // files of a real camera, if there are any at hand
    guard let folder = ProcessInfo.processInfo.environment["FUJILINK_REAL"] else { return }
    for u in ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
        let kind = u.pathExtension.uppercased()
        guard ["RAF", "MP4", "MOV"].contains(kind), let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { continue }
        var n = 0, total = 0
        let p = Inside.Pages(size: d.count) { n += 1; total += $1; return Data(d[$0..<$0 + $1]) }
        let i = (try? kind == "RAF" ? Inside.raf(p) : Inside.film(p)) ?? nil
        check(i?.miniature.map(FileCheck.isSmall) == true, "\(u.lastPathComponent): no miniature")
        print("\(u.lastPathComponent): \(i?.miniature?.count ?? 0) bytes, held \(i?.orientation ?? 0), shape \(i?.shape ?? 0), \(i?.seconds.map { "\($0) s" } ?? "-"); \(n) readings, \(total) bytes")
    }
}
