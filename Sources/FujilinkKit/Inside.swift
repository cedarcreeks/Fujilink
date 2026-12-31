import Foundation

/// What a file tells of itself in a few small readings, for where macOS does not: of a camera on its cable it gives no miniature of
/// the RAF files nor of the films (seen with an X-T30 II), and it never says how long a film lasts. Fujifilm's files carry both.
/// They come from a card that may be damaged: every place that they name has to be in the file, or it is not looked at.
struct Inside: Equatable {
    var miniature: Data?, orientation = 1
    /// Width over height of the photo itself: the miniature may have black bars.
    var shape: Double?
    var seconds: Double?

    /// The file by pieces that start on a multiple of 512, as when copying. It keeps the last one: what is looked for is mostly together.
    final class Pages {
        let size: Int
        private let read: (Int, Int) throws -> Data
        private var at = 0, held: [UInt8] = []
        init(size: Int, _ read: @escaping (_ from: Int, _ count: Int) throws -> Data) { (self.size, self.read) = (size, read) }

        func bytes(_ from: Int, _ count: Int) throws -> [UInt8]? {
            guard from >= 0, count >= 0, count <= 1 << 18, count <= size, from <= size - count else { return nil }
            if from < at || from + count > at + held.count {
                let start = from / 512 * 512, want = min(size - start, max(4096, from - start + count))
                (at, held) = (start, [UInt8](try read(start, want)))
                guard held.count == want else { held = []; return nil }
            }
            return Array(held[from - at..<from - at + count])
        }
    }

    private static func be(_ b: [UInt8], _ i: Int, _ n: Int = 4) -> Int? {
        guard i >= 0, i + n <= b.count else { return nil }
        return Int(exactly: b[i..<i + n].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    // MARK: RAF

    /// Its preview is a JPEG with its own details, and in them there is a miniature.
    static func raf(_ p: Pages) throws -> Inside? {
        guard let h = try p.bytes(0, min(p.size, 0x6C)), h.prefix(15).elementsEqual("FUJIFILMCCD-RAW".utf8),
              let at = be(h, 0x54), let n = be(h, 0x58), at >= 0x6C, at < p.size else { return nil }
        // the details of a JPEG are at its beginning and take 64 KiB at most
        return try p.bytes(at, min(n, p.size - at, 70_000)).flatMap(photo)
    }

    /// From the beginning of a JPEG.
    static func photo(_ j: [UInt8]) -> Inside? {
        guard j.starts(with: [0xFF, 0xD8]) else { return nil }
        var i = 2
        while let mark = be(j, i, 2), mark >= 0xFFE0, mark <= 0xFFEF, let n = be(j, i + 2, 2), n >= 2 {
            let body = min(j.count, i + 4)..<min(j.count, i + 2 + n)
            if mark == 0xFFE1, j[body].starts(with: Array("Exif\0\0".utf8)) { return details(Array(j[body].dropFirst(6))) }
            i += 2 + n
        }
        return nil
    }

    private static func details(_ t: [UInt8]) -> Inside? {
        let small = t.starts(with: Array("II".utf8))
        guard small || t.starts(with: Array("MM".utf8)) else { return nil }
        func number(_ i: Int, _ n: Int) -> Int? {
            guard i >= 0, i + n <= t.count else { return nil }
            let b = t[i..<i + n]
            return (small ? Array(b.reversed()) : Array(b)).reduce(0) { $0 << 8 | Int($1) }
        }
        /// The numbers of a table, and where the next one is.
        func table(_ at: Int) -> (tags: [Int: Int], next: Int?) {
            guard at >= 8, let n = number(at, 2), n <= 512 else { return ([:], nil) }
            var tags: [Int: Int] = [:]
            for k in 0..<n {
                let e = at + 2 + 12 * k
                guard let tag = number(e, 2), let type = number(e + 2, 2), let v = number(e + 8, type == 3 ? 2 : 4) else { break }
                if type == 3 || type == 4, tags[tag] == nil { tags[tag] = v }
            }
            return (tags, number(at + 2 + 12 * n, 4))
        }
        guard let first = number(4, 4) else { return nil }
        let (main, next) = table(first)
        var out = Inside()
        if let o = main[0x0112], (1...8).contains(o) { out.orientation = o }
        if let e = main[0x8769] {
            let (d, _) = table(e)
            if let w = d[0xA002], let h = d[0xA003], w > 0, h > 0 { out.shape = Double(w) / Double(h) }
        }
        if let next {
            let (m, _) = table(next)
            if let at = m[0x0201], let n = m[0x0202], at >= 8, n > 0, at <= t.count, n <= t.count - at { out.miniature = Data(t[at..<at + n]) }
        }
        return out
    }

    // MARK: Films

    /// A film is a chain of boxes, some with others inside. How long it lasts and its shape are at the beginning of `moov`; the
    /// miniature is in Fujifilm's own box, `MVTG`.
    static func film(_ p: Pages) throws -> Inside? {
        var out = Inside(), boxes = 0
        func each(_ from: Int, _ to: Int, _ body: (String, Int, Int) throws -> Void) throws {
            var at = from
            while at <= to - 8, boxes < 200, let h = try p.bytes(at, min(16, to - at)) {
                boxes += 1
                var n = be(h, 0) ?? 0, head = 8
                if n == 1 { (n, head) = (be(h, 8, 8) ?? 0, 16) } else if n == 0 { n = to - at }
                guard n >= head, n <= to - at else { return }
                try body(String(decoding: h[4..<8], as: UTF8.self), at + head, at + n)
                at += n
            }
        }
        /// Version 0 of a box has times of four bytes, and version 1, of eight.
        func start(_ from: Int, _ to: Int, _ count: (Int, Int)) throws -> (b: [UInt8], long: Bool)? {
            guard from < to, let v = try p.bytes(from, 1)?.first, v <= 1, to - from >= (v == 1 ? count.1 : count.0) else { return nil }
            return try p.bytes(from, v == 1 ? count.1 : count.0).map { ($0, v == 1) }
        }
        try each(0, p.size) { kind, from, to in
            guard kind == "moov" else { return }
            try each(from, to) { kind, from, to in
                switch kind {
                case "mvhd":
                    guard let (b, long) = try start(from, to, (20, 32)), let scale = be(b, long ? 20 : 12), let n = be(b, long ? 24 : 16, long ? 8 : 4) else { return }
                    // all ones: it does not know
                    if scale > 0, n > 0, long || n < 0xFFFF_FFFF { out.seconds = Double(n) / Double(scale) }
                case "trak" where out.shape == nil:
                    try each(from, to) { kind, from, to in
                        guard kind == "tkhd", let (b, long) = try start(from, to, (84, 96)), let w = be(b, long ? 88 : 76), let h = be(b, long ? 92 : 80) else { return }
                        if w > 0, h > 0 { out.shape = Double(w) / Double(h) }
                    }
                case "udta":
                    try each(from, to) { kind, from, to in
                        guard kind == "MVTG", let b = try p.bytes(from, min(to - from, 1 << 17)) else { return }
                        if let i = b.indices.dropLast(2).first(where: { b[$0] == 0xFF && b[$0 + 1] == 0xD8 && b[$0 + 2] == 0xFF }) { out.miniature = Data(b[i...]) }
                    }
                default: break
                }
            }
        }
        return out == Inside() ? nil : out
    }
}
