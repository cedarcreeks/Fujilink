// The checks that need no camera: `bash scripts/verify.sh` runs them. The Command Line Tools have no XCTest, so this is a
// plain executable that counts failures and exits non-zero.
import AVFoundation
import CoreGraphics
import Darwin
import Foundation
import ImageIO
@testable import FujilinkKit
import FujilinkUI

// /var is a link to /private/var: the real path, so that what is listed starts with it
let tmp = URL(fileURLWithPath: String(cString: realpath(NSTemporaryDirectory(), nil)!)).appendingPathComponent("fujilink-checks-\(getpid())")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

var failures = 0, checks = 0
func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    checks += 1
    if !ok { failures += 1; print("FAIL: \(what())") }
}

/// A small, seeded generator, so a failing case can be replayed (SplitMix64).
struct Rng {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func int(_ r: ClosedRange<Int>) -> Int { r.lowerBound + Int(next() % UInt64(r.count)) }
    mutating func bool(_ oneIn: Int = 2) -> Bool { int(1...oneIn) == 1 }
    mutating func bytes(_ n: Int) -> [UInt8] { (0..<n).map { _ in UInt8(truncatingIfNeeded: next()) } }
}

/// With `--only returning`, `cable`, `inside`, `sending`, `pairing` or `places`, that part; with `--only core`, all but what goes through the window; without it, everything.
let only = CommandLine.arguments.firstIndex(of: "--only").flatMap { CommandLine.arguments.dropFirst($0 + 1).first }
/// The window's model lives in the main thread, which is this one.
func inTheWindow(_ body: @escaping @MainActor () async -> Void) {
    var done = false
    Task { @MainActor in await body(); done = true }
    while !done { RunLoop.main.run(until: Date() + 0.01) }
}
func finish() -> Never {
    try? FileManager.default.removeItem(at: tmp)
    print("checks: \(checks), failures: \(failures)")
    exit(failures == 0 ? 0 : 1)
}
/// A second of film that opens: macOS does not tell of one on a card that does not. Or so many seconds of a picture.
func realFilm(_ u: URL, _ image: CGImage? = nil, seconds: Int = 1) {
    let (wide, high) = image == nil ? (320, 240) : (900, 600)
    let w = try! AVAssetWriter(outputURL: u, fileType: .mov)
    let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: wide, AVVideoHeightKey: high])
    let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: wide, kCVPixelBufferHeightKey as String: high])
    w.add(i)
    w.startWriting()
    w.startSession(atSourceTime: .zero)
    for n in 0..<10 * seconds {
        var b: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &b)
        if let image, let b {
            CVPixelBufferLockBaseAddress(b, [])
            CGContext(data: CVPixelBufferGetBaseAddress(b), width: wide, height: high, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
            CVPixelBufferUnlockBaseAddress(b, [])
        }
        while !i.isReadyForMoreMediaData { usleep(1000) }
        a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 10))
    }
    i.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    w.finishWriting { done.signal() }
    done.wait()
}

/// `--write-card FOLDER`: the made-up card's files, with their dates, for a disk image that macOS takes for a card.
if let i = CommandLine.arguments.firstIndex(of: "--write-card") {
    let u = URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent("DCIM/100_FUJI")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    if CommandLine.arguments.contains("--photos") { photoCard(u); exit(0) }
    for f in SampleCard.files().values {
        if f.name.hasSuffix("MOV") { realFilm(u.appendingPathComponent(f.name)) } else { try! Data(f.data).write(to: u.appendingPathComponent(f.name)) }
        try! FileManager.default.setAttributes([.creationDate: Item.date(f.date)!, .modificationDate: Item.date(f.date)!], ofItemAtPath: u.appendingPathComponent(f.name).path)
    }
    exit(0)
}
// before anything that uses them: what is declared further down does not exist yet when only one part is run
let allowedOrders: Set<UInt16> = [0x1002, 0x1003, 0x1007, 0x1008, 0x100A, 0x1015, 0x1016, 0x101B, 0x9050, 0x9053, 0x9054, 0x9055]
let allowedSwitches: Set<UInt32> = [0xDF00, 0xDF01, 0xDF22, 0xDF23, 0xDF25, 0xDF28, 0xD226, 0xD227]
let photo = jpeg(900, 600, 1), small = jpeg(300, 200, 2), miniature = jpeg(160, 120, 3)
var rng = Rng(s: 20261223)
let card: [UInt32: SimulatedCamera.File] = [
    1: .init(name: "DSCF0001.JPG", date: "20261220T101112", data: photo, thumbnail: miniature, width: 900, height: 600),
    2: .init(name: "DSCF0002.RAF", date: "20261220T101113", data: raf(small, rng.bytes(2_300_001)), thumbnail: miniature, width: 900, height: 600),
    3: .init(name: "DSCF0003.MOV", date: "20261221T090000", data: film(700_001), thumbnail: miniature, width: 1920, height: 1080),
    40: .init(name: "DSCF0004.JPG", date: "20261222T235959", data: jpeg(640, 420, 4), thumbnail: miniature, width: 640, height: 420),
]
if let i = CommandLine.arguments.firstIndex(of: "--film"), let f = CommandLine.arguments.dropFirst(i + 1).first {
    inTheWindow { await film(URL(fileURLWithPath: f), spanish: CommandLine.arguments.contains("es")) }
    finish()
}
if let i = CommandLine.arguments.firstIndex(of: "--pictures"), let f = CommandLine.arguments.dropFirst(i + 1).first {
    let a = CommandLine.arguments, name = a.firstIndex(of: "--card").flatMap { a.dropFirst($0 + 1).first }
    inTheWindow { await pictures(URL(fileURLWithPath: f), spanish: a.contains("es"), dark: a.contains("dark"), card: name) }
    finish()
}
if only == "returning" { inTheWindow(returning); finish() }
if only == "cable" { inTheWindow(cable); finish() }
if only == "inside" { inTheWindow(inside); finish() }
if only == "places" { locatingCore(); inTheWindow(locating); finish() }
if only == "pairing" { pairingCore(); inTheWindow(pairing); finish() }
if only == "sending" { sendingCore(); inTheWindow(sending); finish() }

// MARK: - What may go out

/// Everything a camera of this program may ever hear, written here a third time.

do {
    let wall = Firewall()
    func command(_ code: UInt16, _ p: [UInt32]) -> [UInt8] { Wire.container(.command, code: code, transaction: 7, content: p.flatMap { Wire.bytes($0) }) }
    // every order number there is, with the parameters any of the good ones takes
    let shapes: [[UInt32]] = [[], [1], [5], [0xD212], [0xFFFF_FFFF, 0, 0], [5, 0, 512], [0, 30000], [0x1000_0001], [0, 0, 0, 0]]
    var passed: Set<UInt16> = []
    for code in UInt16.min...UInt16.max where shapes.contains(where: { wall.refusal(command(code, $0)) == nil }) { passed.insert(code) }
    check(passed == allowedOrders.subtracting([0x1016]), "the firewall lets through \(passed.map { String($0, radix: 16) }.sorted())")
    // every property, read and set
    var read = 0, set: Set<UInt32> = []
    for prop in UInt32(0)...0xFFFF {
        if wall.refusal(command(0x1015, [prop])) == nil { read += 1 }
        for v in [UInt16(0), 1, 2, 5, 6, 11, 20] {
            if wall.refusal(command(0x1016, [prop]) + Wire.container(.data, code: 0x1016, transaction: 7, content: Wire.bytes(v))) == nil { set.insert(prop) }
        }
    }
    check(read == Order.Property.allCases.count, "\(read) properties can be read and the list has \(Order.Property.allCases.count)")
    check(set == [0xDF00, 0xDF01, 0xD226, 0xD227], "these can be set: \(set.map { String($0, radix: 16) })")
    func setting(_ prop: UInt32, _ v: [UInt8]) -> [UInt8] { command(0x1016, [prop]) + Wire.container(.data, code: 0x1016, transaction: 7, content: v) }
    for (prop, good) in [(UInt32(0xDF00), [6]), (0xDF01, [2, 11, 20]), (0xD226, [0, 2]), (0xD227, [0, 1])] as [(UInt32, [Int])] {
        let ok = (0...0xFFFF).filter { wall.refusal(setting(prop, Wire.bytes(UInt16($0)))) == nil }
        check(ok == good, "\(String(prop, radix: 16)) can be set to \(ok.prefix(9))")
        check(wall.refusal(setting(prop, Wire.bytes(UInt32(good[0])))) != nil, "\(String(prop, radix: 16)): four bytes instead of two")
    }
    var heard = Firewall()
    let four = Wire.bytes(UInt32(4))
    check(heard.refusal(setting(0xDF28, four)) != nil, "a version nobody has said can be sent")
    heard.heard(0xDF28, four)
    check(heard.refusal(setting(0xDF28, four)) == nil, "the version the camera said cannot be sent back")
    check(heard.refusal(setting(0xDF28, Wire.bytes(UInt32(5)))) != nil && heard.refusal(setting(0xDF25, four)) != nil, "a version changed on the way")
    check(wall.refusal(command(0x101B, [1, 0, 0x10_0001])) != nil && wall.refusal(command(0x101B, [1, 0, 0])) != nil, "pieces of any length")
    // content where there should be none, an order hidden behind another, and cut orders
    check(wall.refusal(command(0x1008, [1]) + command(0x100B, [1])) != nil, "an order hidden behind another")
    check(wall.refusal(command(0x1008, [1]) + Wire.container(.data, code: 0x1008, transaction: 7, content: [1])) != nil, "content in a reading")
    check(wall.refusal(setting(0xD227, [1, 0]) + [0]) != nil, "bytes after a switch")
    check(wall.refusal(Array(command(0x1008, [1]).dropLast())) != nil && wall.refusal([]) != nil, "a cut order")

    // everything `Order` can say passes; random bytes do not; and a good order with a bit changed is still harmless or is stopped
    var r = Rng(s: 1)
    for p in Order.Version.allCases { heard.heard(p.rawValue, four) }
    func anyOrder() -> Order {
        switch r.int(0...12) {
        case 0: return .openSession
        case 1: return .closeSession
        case 2: return .read(Order.Property.allCases[r.int(0...Order.Property.allCases.count - 1)])
        case 3: return .set(.gallery(Order.Gallery.allCases[r.int(0...2)]))
        case 4: return .set(.agree(Order.Version.allCases[r.int(0...2)], four))
        case 5: return .set(r.bool() ? .wholePhotos(r.bool()) : .realSizes(r.bool()))
        case 6: return .handles
        case 7: return .info(UInt32(truncatingIfNeeded: r.next()))
        case 8: return .thumbnail(UInt32(truncatingIfNeeded: r.next()))
        case 9: return .part(UInt32(truncatingIfNeeded: r.next()), offset: UInt32(truncatingIfNeeded: r.next()), length: UInt32(r.int(1...Int(Order.window))))
        case 10: return .set(.remoteAccess)
        case 11: return r.bool() ? .galleryFirstInfo : .galleryFirstThumbnail
        default: return r.bool() ? .galleryFilters : .galleryDates
        }
    }
    var refused = 0, strange = 0, through = 0
    for _ in 0..<20_000 {
        let good = anyOrder().packet(transaction: UInt32(truncatingIfNeeded: r.next()))
        if heard.refusal(good) != nil { refused += 1 }
        var b = good
        b[r.int(0...b.count - 1)] ^= UInt8(1 << r.int(0...7))
        if heard.refusal(b) == nil {
            through += 1
            let code = Wire.u16(b, 6)
            if !allowedOrders.contains(code) || (code == 0x1016 && !allowedSwitches.contains(Wire.u32(b, 12))) { strange += 1 }
        }
        if heard.refusal(r.bytes(r.int(0...90))) == nil { strange += 1 }
    }
    check(refused == 0, "\(refused) good orders are refused")
    check(strange == 0 && through > 1000, "\(strange) altered orders get through (of \(through))")
}

// The same wall, where it counts: what no `Order` can say is asked of the socket itself, with a camera listening
func forbidden(_ port: UInt16) {
    let log = SessionLog(folder: nil), link = Link(log: log, stop: Stop())
    do {
        try link.connect(host: "127.0.0.1", port: port, timeout: 1)
        _ = try link.greet(name: "x", timeout: 1, pause: 0)
        try link.send(.openSession, timeout: 1)
    } catch { return check(false, "the wall's camera: \(error)") }
    for (what, b) in [("delete", Wire.container(.command, code: 0x100B, transaction: 2, content: Wire.bytes(UInt32(1)) + Wire.bytes(UInt32(0)))),
                      ("format", Wire.container(.command, code: 0x100F, transaction: 2, content: Wire.bytes(UInt32(1)))),
                      ("set the clock", Wire.container(.command, code: 0x1016, transaction: 2, content: Wire.bytes(UInt32(0x5011)))
                        + Wire.container(.data, code: 0x1016, transaction: 2, content: Wire.string("20200101T000000")))] {
        do { try link.send(b, what); check(false, "it lets \(what) out") } catch {
            if case LinkError.forbidden = error {} else { check(false, "\(what): \(error)") }
        }
    }
    check((try? link.send(.read(.events), timeout: 1)) != nil, "after a refusal the conversation does not go on")
    link.close()
    check(log.lines.filter { $0.contains("REFUSED") }.count == 3, "a refusal is not in the log")
}

// MARK: - A camera that is not there

func jpeg(_ w: Int, _ h: Int, _ seed: UInt64) -> [UInt8] {
    var r = Rng(s: seed)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let px = c.data!.bindMemory(to: UInt8.self, capacity: c.bytesPerRow * h)
    for i in 0..<c.bytesPerRow * h { px[i] = UInt8(truncatingIfNeeded: r.next()) }
    let d = NSMutableData()
    let dest = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, c.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return [UInt8](d as Data)
}
func raf(_ preview: [UInt8], _ sensor: [UInt8]) -> [UInt8] {
    func be(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) } }
    let head = 0x94, notes = 100
    var b = Array("FUJIFILMCCD-RAW 0201FF000000".utf8)
    b += [UInt8](repeating: 0, count: 0x54 - b.count)
    for n in [head, preview.count, head + preview.count, notes, head + preview.count + notes, sensor.count] { b += be(n) }
    b += [UInt8](repeating: 0, count: head - b.count)
    return b + preview + [UInt8](repeating: 9, count: notes) + sensor
}
func film(_ n: Int) -> [UInt8] {
    func box(_ k: String, _ d: [UInt8]) -> [UInt8] { [24, 16, 8, 0].map { UInt8((d.count + 8) >> $0 & 0xFF) } + Array(k.utf8) + d }
    var r = Rng(s: 3)
    return box("ftyp", Array("qt  ".utf8)) + box("mdat", r.bytes(n)) + box("moov", r.bytes(300))
}
do {
    let cam = SimulatedCamera(files: [:])!
    forbidden(cam.port)
    cam.waitForSilence()
    check(cam.violations.isEmpty && cam.orders.map(\.code) == [0x1002, 0x1015], "the camera heard \(cam.violations) \(cam.orders.map(\.code))")
    cam.shutDown()
}

struct Result {
    var error: Error?
    var outcomes: [UInt32: Copier.Outcome] = [:]
    var session: CameraSession, camera: SimulatedCamera, folder: URL
    var steps: [CameraSession.Step] = []
    var last: LinkError? { error as? LinkError }
}
/// Opens the simulated camera, copies `which` (all by default) and closes, as the app does.
func visit(_ how: SimulatedCamera.Behaviour = .init(), card: [UInt32: SimulatedCamera.File] = card, which: [UInt32]? = nil, folder: URL? = nil,
           gallery: Order.Gallery? = nil, during: ((CameraSession, Int) -> Void)? = nil) -> Result {
    let cam = SimulatedCamera(files: card, behaviour: how)!
    defer { cam.shutDown() }
    var s = CameraSession.Settings()
    s.host = "127.0.0.1"; s.port = cam.port; s.settle = 0; s.pollEvery = 0.01; s.gallery = gallery
    (s.answerTimeout, s.pieceTimeout, s.acceptTimeout) = (0.4, 0.4, 1.5)
    let session = CameraSession(settings: s, log: SessionLog(folder: nil))
    let folder = folder ?? tmp.appendingPathComponent(UUID().uuidString)
    var out = Result(session: session, camera: cam, folder: folder)
    do {
        try session.open { out.steps.append($0) }
        for h in which ?? session.handles {
            out.outcomes[h] = try Copier(folder: folder).copy(h, from: session) { n, _ in during?(session, n) }
        }
    } catch { out.error = error }
    session.close()
    cam.waitForSilence()
    return out
}
func files(_ u: URL) -> [String: Data] {
    var out: [String: Data] = [:]
    for case let f as URL in FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init()
    where (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
        out[String(f.path.dropFirst(u.path.count + 1))] = try? Data(contentsOf: f)
    }
    return out
}
func whole(_ r: Result, _ what: String, gallery: Order.Gallery) {
    check(r.error == nil, "\(what): \(r.error.map { "\($0)" } ?? "")\n\(r.session.log.lines.suffix(6).joined(separator: "\n"))")
    check(r.session.gallery == gallery && r.session.handles == [40, 3, 2, 1], "\(what): gallery \(String(describing: r.session.gallery)), files \(r.session.handles)")
    let got = files(r.folder)
    check(Set(got.keys) == ["DSCF0001.JPG", "DSCF0002.RAF", "DSCF0003.MOV", "DSCF0004.JPG"], "\(what): \(got.keys.sorted())")
    for f in card.values { check(got.contains { $0.key.hasSuffix(f.name) && $0.value == Data(f.data) }, "\(what): \(f.name) is not identical") }
    check(r.camera.violations.isEmpty, "\(what): \(r.camera.violations)")
    check(r.camera.politeEnds == 1, "\(what): \(r.camera.politeEnds) polite goodbyes")
}

do {
    let r = visit()
    whole(r, "current camera", gallery: .current)
    check(r.session.cameraName == "X-T30 II", "the camera is called \(r.session.cameraName)")
    check(r.steps == [.connecting, .greeting, .openingGallery, .ready], "steps: \(r.steps)")
    check(r.outcomes.values.allSatisfy { if case .copied(_, reduced: false) = $0 { return true } else { return false } }, "outcomes: \(r.outcomes)")
    let when = try? FileManager.default.attributesOfItem(atPath: r.folder.appendingPathComponent("DSCF0004.JPG").path)[.modificationDate] as? Date
    check(when == Item.date("20261222T235959"), "the copy keeps its date: \(String(describing: when))")
    // a second visit copies nothing again, and what is there is not touched
    let again = visit(folder: r.folder)
    check(again.error == nil && again.outcomes.values.allSatisfy { if case .alreadyThere = $0 { return true } else { return false } }, "again: \(again.outcomes)")
    check(!again.camera.orders.contains { $0.code == 0x101B }, "it reads again what it already has")
    // the same name with other contents: both stay
    var other = card
    other[1]!.data = jpeg(900, 600, 77)
    let third = visit(card: other, which: [1], folder: r.folder)
    let now = files(r.folder)
    check(third.error == nil && now["DSCF0001.JPG"] == Data(photo) && now["DSCF0001_2026-12-20.JPG"] == Data(other[1]!.data), "same name: \(now.keys.sorted())")
}
do {
    // After 9999 the camera starts again at 0001: another photo with a taken name gets its date, also when it is as long
    let later = SimulatedCamera.File(name: "DSCF0002.RAF", date: "20281103T120000", data: raf(small, rng.bytes(2_300_001)), thumbnail: miniature, width: 900, height: 600)
    check(later.data.count == card[2]!.data.count, "the check needs two of the same length")
    let first = visit(which: [2]), second = visit(card: [2: later], folder: first.folder)
    let both = ["DSCF0002.RAF": Data(card[2]!.data), "DSCF0002_2028-11-03.RAF": Data(later.data)]
    check(second.error == nil && files(first.folder) == both, "ten thousand photos later: \(files(first.folder).keys.sorted()) \(String(describing: second.error))")
    // each is found under its own name, also when the other has gone
    try? FileManager.default.removeItem(at: first.folder.appendingPathComponent("DSCF0002.RAF"))
    let third = visit(card: [2: later], folder: first.folder)
    check(files(first.folder).keys.sorted() == ["DSCF0002_2028-11-03.RAF"], "a photo with its date is copied again: \(files(first.folder).keys.sorted()) \(third.outcomes)")
    // whatever names, days and lengths repeat, every photo ends up in the folder once, and nothing is copied twice
    for round in 0..<12 {
        var many: [UInt32: SimulatedCamera.File] = [:]
        for h in UInt32(1)...30 {
            let name = "DSCF000\(rng.next() % 3).\(["RAF", "JPG"][Int(rng.next() % 2)])", date = String(format: "202%d1220T1%d1%d12", Int(rng.next() % 3) + 6, Int(rng.next() % 3), Int(rng.next() % 3))
            let data = name.hasSuffix("JPG") ? jpeg(60, 40, UInt64(h)) : raf(small, rng.bytes(500 + Int(rng.next() % 2)))
            many[h] = .init(name: name, date: date, data: data, width: 60, height: 40)
        }
        // two at the same second and with the same name and length cannot be told apart, nor can a camera take them
        var seen: Set<String> = []
        many = many.filter { seen.insert("\($0.value.name) \($0.value.date) \($0.value.data.count)").inserted }
        let a = visit(card: many), there = files(a.folder), b = visit(card: many, folder: a.folder)
        check(a.error == nil && b.error == nil && there.count == many.count && Set(there.values) == Set(many.values.map { Data($0.data) }),
              "round \(round): \(many.count) photos, \(there.count) in the folder \(String(describing: a.error))")
        check(files(a.folder) == there && b.outcomes.values.allSatisfy { if case .alreadyThere = $0 { return true } else { return false } }, "round \(round): copied twice")
    }
    // The camera says the time without its zone, in UTC, and the photo says it with it: the file gets the photo's
    let utc = ISO8601DateFormatter().date(from: "2026-12-22T14:14:29Z")!
    func shot(_ at: String) -> SimulatedCamera.File {
        .init(name: "DSCF8911.JPG", date: "20261222T141429", data: SampleCard.jpeg(300, 200, hue: 0.3, taken: (at, "+02:00")), thumbnail: miniature, width: 300, height: 200)
    }
    let real = visit(card: [2: shot("2026:12:22 16:14:29")]), u = real.folder.appendingPathComponent("DSCF8911.JPG")
    func date(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
    check(date(u) == utc, "the date of the file: \(String(describing: date(u)))")
    // it is known by what it says inside, even if its file is given another date; another photo with that name is not it
    let cam = SimulatedCamera(files: [2: shot("2026:12:22 16:14:29")])!
    var cs = CameraSession.Settings()
    (cs.host, cs.port, cs.settle, cs.answerTimeout, cs.pieceTimeout) = ("127.0.0.1", cam.port, 0, 0.4, 0.4)
    let s = CameraSession(settings: cs, log: SessionLog(folder: nil))
    do {
        try s.open()
        let item = try s.glance(2).item, copier = Copier(folder: real.folder)
        check(item.taken == utc, "the camera's time: \(String(describing: item.taken))")
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
        check(copier.has(item), "with another date in its file, it is not known")
        // the same photo and another, copied there by other means: what they say inside decides
        for (at, isIt) in [("2026:12:22 16:14:29", true), ("2026:12:22 16:19:29", false)] {
            try FileManager.default.removeItem(at: u)
            try Data(shot(at).data).write(to: u)
            check(copier.has(item) == isIt, "a photo of \(at) that came by another way")
        }
        try FileManager.default.setAttributes([.modificationDate: utc], ofItemAtPath: u.path)
        check(!copier.has(item), "a photo of five minutes later passes for it")
    } catch { check(false, "dates: \(error)") }
    s.close()
    cam.shutDown()
}
do {
    var b = SimulatedCamera.Behaviour()
    b.remoteVersion = 0x2_0004; b.galleryVersion = nil
    whole(visit(b), "camera from before the current app", gallery: .remote)
    b = .init(); b.refusesGalleries = [20]
    whole(visit(b), "says no to the current gallery", gallery: .remote)
    b.refusesGalleries = [20, 11]
    whole(visit(b), "says no to two", gallery: .all)
    b.refusesGalleries = [20, 11, 2]
    let no = visit(b)
    check(no.last == .answered(0x201C, "set gallery(FujilinkKit.Order.Gallery.all) DF01=02 00"), "says no to all: \(String(describing: no.error))")
    check(no.camera.politeEnds == 1 && no.camera.violations.isEmpty, "says no to all: goodbyes \(no.camera.politeEnds)")
    b = .init(); b.state = 2; b.remoteVersion = nil; b.galleryVersion = nil
    whole(visit(b), "old camera", gallery: .all)
    whole(visit(gallery: .remote), "chosen by hand", gallery: .remote)
    b = .init(); b.waitsForOK = 3; b.busyGreetings = 2; b.busySwitches = 2
    let slow = visit(b)
    whole(slow, "slow and asks for OK", gallery: .current)
    check(slow.steps == [.connecting, .greeting, .waitingForOK, .openingGallery, .ready], "steps: \(slow.steps)")
    b = .init(); b.cutsPieces = true
    whole(visit(b), "cuts the pieces", gallery: .current)
    b = .init(); b.misplacesLength = true
    whole(visit(b), "the length in another place", gallery: .current)
    // no list: the files are taken as 1…n
    b = .init(); b.state = 2; b.refusesHandles = true
    let seq: [UInt32: SimulatedCamera.File] = [1: card[1]!, 2: card[40]!]
    let blind = visit(b, card: seq)
    check(blind.error == nil && blind.session.handles == [2, 1] && files(blind.folder).count == 2, "no list: \(blind.session.handles)")
    // the newest first, whichever way the camera counts: an X-T30 II gives number 1 to the newest
    let numbered: [UInt32: SimulatedCamera.File] = [1: card[40]!, 2: card[3]!, 3: card[2]!, 4: card[1]!]
    for (what, cards, newest) in [("1 is the newest", numbered, [UInt32(1), 2, 3, 4]), ("1 is the oldest", card, [40, 3, 2, 1])] {
        for g in Order.Gallery.allCases {
            for oldest in [false, true] {
                b = .init(); b.listsOldestFirst = oldest
                let v = visit(b, card: cards, which: [], gallery: g)
                check(v.error == nil && v.session.handles == newest, "\(what), gallery \(g), list \(oldest ? "from the oldest" : "from the newest"): \(v.session.handles) \(v.error.map { "\($0)" } ?? "")")
            }
        }
    }
    // which kinds of file each way of opening the card gives, with a camera whose current gallery leaves the RAFs out
    for g in Order.Gallery.allCases {
        b = .init(); b.currentHidesRaw = true
        let c = SimulatedCamera(files: SampleCard.files(24), behaviour: b)!
        var s = CameraSession.Settings()
        (s.host, s.port, s.settle, s.gallery) = ("127.0.0.1", c.port, 0.01, g)
        let session = CameraSession(settings: s, log: SessionLog(folder: nil))
        let o = Swift.Result { try session.open(); return try session.offer(looking: 24) }
        session.close()
        guard case let .success(o) = o else { check(false, "what gallery \(g) offers: \(o)"); continue }
        let raws = o.seen.filter { $0.what.contains(".RAF") }.count, hides = g == .current
        check(o.listed == (hides ? 21 : 24) && o.onTheCard == 24 && o.plainList == 24 && raws == 3 && o.raw != nil,
              "what gallery \(g) offers: \(o.listed) of \(o.onTheCard), plain \(String(describing: o.plainList)), \(raws) RAF")
        c.waitForSilence()
        check(c.violations.isEmpty, "asking what gallery \(g) offers: \(c.violations)")
    }
    // and with one that refuses them, as an X-T30 II does: every number is asked for, and what is refused, once more as for copying
    do {
        b = .init(); b.refusesRaw = true; b.refusesHandles = true
        let c = SimulatedCamera(files: SampleCard.files(24), behaviour: b)!
        var s = CameraSession.Settings()
        (s.host, s.port, s.settle) = ("127.0.0.1", c.port, 0.01)
        let session = CameraSession(settings: s, log: SessionLog(folder: nil))
        let o = Swift.Result { try session.open(); return try session.offer(looking: 24) }
        session.close()
        c.waitForSilence()
        if case let .success(o) = o {
            let again = o.seen.filter { $0.what.hasPrefix("as for copying") }
            check(o.listed == 21 && o.onTheCard == 24 && o.plainList == nil && o.raw == nil, "a camera that refuses RAFs: \(o.listed) of \(o.onTheCard)")
            check(again.filter { $0.what.contains("200F") }.count == 3 && again.filter { $0.what.contains("2009") }.count == 2, "the refused ones, once more: \(again)")
            check(c.violations.isEmpty && c.politeEnds == 1, "a camera that refuses RAFs: \(c.violations)")
        } else { check(false, "a camera that refuses RAFs: \(o)") }
    }
    // whether the Mac is on the camera's network, with the addresses that an X-T30 II gave (23-12-2026) and with others
    for (a, m, yes) in [("192.168.16.2", "255.255.0.0", true), ("192.168.84.2", "255.255.0.0", true), ("192.168.0.5", "255.255.255.0", true),
                        ("192.168.1.132", "255.255.255.0", false), ("172.20.10.9", "255.255.255.240", false), ("10.0.0.2", "255.0.0.0", false),
                        ("169.254.8.1", "255.255.0.0", false), ("192.168.0.5", "0.0.0.0", false)] {
        check(Network.reaches(Network.cameraAddress, from: a, mask: m) == yes, "\(a) with \(m): on the camera's network, \(!yes)")
    }
    check(Network.addresses().contains { $0 == ("lo0", "127.0.0.1", "255.0.0.0") }, "the Mac's own addresses: \(Network.addresses())")
    // the kind, by the name
    for (n, k) in [("DSCF0001.JPG", Item.Kind.jpeg), ("a.raf", .raw), ("DSCF0002.MOV", .film), ("DSCF0002.mp4", .film), ("DSCF0003.HIF", .heif), ("photo-7", .jpeg)] {
        let i = Item(handle: 1, info: [UInt8](repeating: 0, count: 52) + Wire.string(n) + [0, 0, 0, 0], realSize: false)
        check(i?.kind == k, "\(n) is \(String(describing: i?.kind)), not \(k)")
    }
    // an empty card
    let empty = visit(card: [:])
    check(empty.error == nil && empty.session.handles.isEmpty && empty.camera.politeEnds == 1, "empty card: \(String(describing: empty.error))")
}

// MARK: - Things that go wrong: an error that says what, nothing half done, nothing said to the camera that should not be

do {
    typealias B = SimulatedCamera.Behaviour
    func bad(_ what: String, _ edit: (inout B) -> Void, polite: Bool, _ expected: (Error) -> Bool) {
        var b = B()
        edit(&b)
        let t0 = Date(), r = visit(b, which: [2])
        check(r.error.map(expected) == true, "\(what): \(r.error.map { "\($0)" } ?? "no error")")
        check(files(r.folder).isEmpty, "\(what): left \(files(r.folder).keys.sorted())")
        check(r.camera.violations.isEmpty, "\(what): \(r.camera.violations)")
        check((r.camera.politeEnds == 1) == polite, "\(what): \(r.camera.politeEnds) polite goodbyes")
        check(-t0.timeIntervalSinceNow < 3, "\(what): took \(-t0.timeIntervalSinceNow) s")
    }
    func isTimeout(_ e: Error) -> Bool { if case LinkError.timedOut = e { return true } else { return false } }
    func isGarbled(_ e: Error) -> Bool { if case LinkError.garbled = e { return true } else { return false } }
    bad("nobody presses OK", { $0.waitsForOK = 1_000_000 }, polite: true, isTimeout)
    bad("silent when the gallery opens", { $0.silentTo = 0x9054 }, polite: false, isTimeout)
    bad("silent in the middle of a photo", { $0.silentTo = 0x101B }, polite: false, isTimeout)
    bad("hangs up", { $0.hangsUpAfterPieces = 1 }, polite: false) { $0 as? LinkError == .closed }
    bad("the file ends early", { $0.endsAt = 1_500_000 }, polite: true, isGarbled)
    bad("answers another order", { $0.confusesPiece = 2 }, polite: false, isGarbled)
    bad("an answer without end", { $0.absurdLength = 0xFFFF_FFF0 }, polite: false, isGarbled)
    bad("the file changes", { $0.cutsPieces = true; $0.unstable = true }, polite: true) { "\($0)".contains("changed while") }
    bad("more than asked for", { $0.overflowsPiece = 2 }, polite: true) { "\($0)".contains("more bytes than asked for") }
    // stopping: the piece on its way arrives, the camera is told goodbye, and nothing is left
    let r = visit(which: [2]) { s, _ in s.stop.raise() }
    check(r.last == .cancelled && files(r.folder).isEmpty && r.camera.politeEnds == 1, "stopped: \(String(describing: r.error)), \(r.camera.politeEnds)")
    // another program puts a file with that name while ours arrives: it stays, and ours goes
    let dir = tmp.appendingPathComponent(UUID().uuidString), theirs = dir.appendingPathComponent("DSCF0002.RAF")
    let race = visit(which: [2], folder: dir) { _, _ in try? Data([1, 2, 3]).write(to: theirs) }
    if case CopyError.disk? = race.error {} else { check(false, "a name taken meanwhile: \(String(describing: race.error))") }
    check(files(dir) == ["DSCF0002.RAF": Data([1, 2, 3])], "a name taken meanwhile: \(files(dir))")
    // the miniatures, each asked for after its details, and what is not one
    var mixed = card
    mixed[3]!.thumbnail = [UInt8](repeating: 7, count: 500)
    mixed[2]!.thumbnail = []
    let mini = SimulatedCamera(files: mixed)!
    var ms = CameraSession.Settings()
    (ms.host, ms.port, ms.settle, ms.answerTimeout, ms.pieceTimeout) = ("127.0.0.1", mini.port, 0, 0.4, 0.4)
    let look = CameraSession(settings: ms, log: SessionLog(folder: nil))
    do {
        try look.open()
        let opened = mini.orders.count
        for h in [UInt32(1), 40] { check(try look.glance(h).thumbnail == Data(miniature), "the miniature of \(h)") }
        check(try look.glance(2).thumbnail == nil && look.glance(3).thumbnail == nil, "a miniature that is none")
        // Details are what takes a real camera long: browsing asks for them once per file, without what makes them slow
        var asked = mini.orders[opened...].filter { [0x1008, 0x100A].contains($0.code) }.map { "\(String($0.code, radix: 16)) \($0.parameters[0])" }
        check(asked == ["1008 1", "100a 1", "1008 40", "100a 40", "1008 2", "100a 2", "1008 3", "100a 3"], "browsing asks \(asked)")
        check(!mini.orders.contains { $0.code == 0x1016 && [0xD226, 0xD227].contains($0.parameters[0]) && Wire.u16($0.value, 0) != 0 }, "browsing turns on what makes the camera slow")
        let seen = try look.glance(1).item
        check(seen.name == "DSCF0001.JPG" && seen.size == nil && seen.taken == Item.date("20261220T101112") && seen.pixels == (900, 600), "seen at a glance: \(seen)")
        // copying after browsing: whole, and its details asked for once
        let before = mini.orders.count, dir = tmp.appendingPathComponent(UUID().uuidString), copier = Copier(folder: dir)
        check(!copier.has(seen), "it says it has what it has not")
        _ = try copier.copy(1, from: look)
        asked = mini.orders[before...].filter { $0.code == 0x1008 }.map { "\($0.parameters[0])" }
        check(asked == ["1"] && files(dir) == ["DSCF0001.JPG": Data(photo)], "copying asks for the details of \(asked), copies \(files(dir).keys)")
        check(copier.has(seen), "it does not know what it has just copied")
        // what is already here, without its length: neither a reduced copy nor another photo with its name is the photo
        let copy = dir.appendingPathComponent("DSCF0001.JPG")
        try Data(small).write(to: copy)
        try FileManager.default.setAttributes([.modificationDate: seen.taken!], ofItemAtPath: copy.path)
        check(!copier.has(seen), "a reduced copy passes for the photo")
        try FileManager.default.removeItem(at: copy) // and with it what Fujilink noted: this one is somebody else's
        try Data(photo).write(to: copy)
        check(!copier.has(seen), "another photo with the same name passes for it")
        try Data(photo).write(to: dir.appendingPathComponent("DSCF0001_2026-12-20.JPG"))
        try FileManager.default.setAttributes([.modificationDate: seen.taken!], ofItemAtPath: dir.appendingPathComponent("DSCF0001_2026-12-20.JPG").path)
        check(copier.has(seen), "it does not find its second copy")
        // and back to browsing: the switches go off again
        let film = try look.info(3)
        _ = try look.glance(40)
        let last = Dictionary(mini.orders.filter { $0.code == 0x1016 }.map { ($0.parameters[0], Wire.u16($0.value, 0)) }) { $1 }
        check(last[0xD226] == 0 && last[0xD227] == 0, "after copying, browsing goes on slowly: \(last)")
        // another file has been looked at since: the camera has to be told again which one is wanted, or it says nothing
        _ = try copier.copy(film, from: look)
        check(files(dir)["DSCF0003.MOV"] == Data(card[3]!.data), "a copy after looking at another file: \(files(dir).keys)")
    } catch { check(false, "miniatures: \(error)") }
    look.close()
    mini.waitForSilence()
    check(mini.violations.isEmpty && mini.politeEnds == 1, "browsing and copying: \(mini.violations), \(mini.politeEnds)")
    mini.shutDown()
    // a photo of a camera held on its side is shown upright, without the bars of its miniature: red is on the left as it comes
    func halves() -> [UInt8] {
        let c = CGContext(data: nil, width: 160, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 7, width: 80, height: 106))
        c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 80, y: 7, width: 80, height: 106))
        let d = NSMutableData(), dest = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, nil); CGImageDestinationFinalize(dest)
        return [UInt8](d as Data)
    }
    for (o, red) in [(1, "left"), (3, "right"), (6, "top"), (8, "bottom")] {
        let cam = SimulatedCamera(files: [5: .init(name: "A.JPG", date: "20261220T101112", data: photo, thumbnail: halves(), orientation: o)])!
        ms.port = cam.port
        let s = CameraSession(settings: ms, log: SessionLog(folder: nil))
        do {
            try s.open()
            let g = try s.glance(5), i = Miniature.upright(g.thumbnail!, of: g.item)!
            var px = [UInt8](repeating: 0, count: i.width * i.height * 4)
            CGContext(data: &px, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            func isRed(_ x: Int, _ y: Int) -> Bool { px[(y * i.width + x) * 4] > 150 && px[(y * i.width + x) * 4 + 2] < 100 }
            let (w, h) = (i.width, i.height), at = ["left": isRed(3, h / 2), "right": isRed(w - 4, h / 2), "top": isRed(w / 2, 3), "bottom": isRed(w / 2, h - 4)]
            check(g.item.orientation == o && (w, h) == (o > 4 ? (107, 160) : (160, 107)) && at[red]! && !at[["left": "right", "right": "left", "top": "bottom", "bottom": "top"][red]!]!,
                  "orientation \(o): \(g.item.orientation), \(w)×\(h), red at \(at)")
        } catch { check(false, "orientation \(o): \(error)") }
        s.close()
        cam.shutDown()
    }
    // small copies are told apart
    var b = B(); b.alwaysReduced = small
    let red = visit(b, which: [1])
    if case .copied(_, reduced: true)? = red.outcomes[1] {} else { check(false, "a small copy passes for the photo: \(red.outcomes)") }
    // damage inside the file
    var c = card
    c[1]!.data = Array(photo.prefix(photo.count * 2 / 3))
    c[2]!.data = Array(card[2]!.data.prefix(2_000_000))
    c[3]!.data = Array(card[3]!.data.dropLast(50))
    for h in [UInt32(1), 2, 3] {
        let d = visit(card: c, which: [h])
        if case CopyError.damaged? = d.error {} else { check(false, "damaged \(h): \(String(describing: d.error))") }
        check(files(d.folder).isEmpty && d.camera.politeEnds == 1, "damaged \(h): left \(files(d.folder).keys)")
    }
    // a name that tries to go elsewhere
    for n in ["../../evil.JPG", "/etc/x.JPG", ".hidden", "a/b", "ñ.JPG", ""] {
        let e = visit(card: [9: .init(name: n, date: "20261220T101112", data: photo, width: 900, height: 600)])
        check(e.error == nil && files(e.folder).keys.sorted() == ["photo-9"], "name «\(n)»: \(files(e.folder).keys) \(String(describing: e.error))")
    }
    let undated = visit(card: [9: .init(name: "A.JPG", date: "2", data: photo, width: 900, height: 600)])
    check(files(undated.folder).keys.sorted() == ["A.JPG"], "without date: \(files(undated.folder).keys)")
    // nobody there
    var s = CameraSession.Settings(); s.host = "127.0.0.1"; s.port = 9; s.connectTimeout = 1
    do { try CameraSession(settings: s, log: SessionLog(folder: nil)).open(); check(false, "opens nothing") } catch {
        if case LinkError.cannotConnect = error {} else { check(false, "nobody there: \(error)") }
    }
}

// Any mixture of faults: whatever happens, no order out of the list, no wrong copy with a good name, nothing left halfway
do {
    var copied = 0, failed = 0
    let little: [UInt32: SimulatedCamera.File] = [
        1: .init(name: "A.JPG", date: "20261220T101112", data: small, thumbnail: miniature, width: 300, height: 200),
        2: .init(name: "B.RAF", date: "20261220T101112", data: raf(small, rng.bytes(1_200_000)), thumbnail: miniature, width: 300, height: 200),
    ]
    let lock = NSLock()
    let seeds = (0..<240).map { _ in rng.next() }
    DispatchQueue.concurrentPerform(iterations: seeds.count) { k in
        var r = Rng(s: seeds[k]), b = SimulatedCamera.Behaviour()
        if r.bool(4) { b.state = 2 }
        if r.bool(3) { b.remoteVersion = r.bool() ? nil : 0x2_0004 }
        if r.bool(3) { b.galleryVersion = nil }
        for g in [UInt16(20), 11, 2] where r.bool(4) { b.refusesGalleries.insert(g) }
        b.refusesHandles = r.bool(6); b.busyGreetings = r.int(0...3); b.busySwitches = r.int(0...2); b.waitsForOK = r.int(0...2)
        b.cutsPieces = r.bool(3); b.unstable = r.bool(12)
        if r.bool(10) { b.silentTo = Array(allowedOrders)[r.int(0...allowedOrders.count - 1)] }
        if r.bool(8) { b.hangsUpAfterPieces = r.int(0...4) }
        if r.bool(10) { b.endsAt = r.int(0...900_000) }
        if r.bool(10) { b.confusesPiece = r.int(1...3) }
        let stopAt = r.bool(8) ? r.int(0...1_000_000) : Int.max
        let v = visit(b, card: little) { s, n in if n > stopAt { s.stop.raise() } }
        let got = files(v.folder)
        lock.withLock {
            check(v.camera.violations.isEmpty, "seed \(seeds[k]): \(v.camera.violations) with \(b)")
            for (n, d) in got { check(little.values.contains { n.hasSuffix($0.name) && Data($0.data) == d }, "seed \(seeds[k]): \(n) is wrong, with \(b)") }
            check(v.error != nil || got.count == 2, "seed \(seeds[k]): \(got.count) copies and no error, with \(b)")
            if v.error == nil { copied += 1 } else { failed += 1 }
        }
    }
    check(copied > 40 && failed > 40, "the mixture is not one: \(copied) good, \(failed) bad")
}

// The judge sees: a camera of these that is asked to delete says so
do {
    let cam = SimulatedCamera(files: card)!
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var a = sockaddr_in()
    a.sin_family = sa_family_t(AF_INET); a.sin_port = cam.port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
    _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    let say = Wire.greeting(name: "x") + Order.openSession.packet(transaction: 1) + Wire.container(.command, code: 0x100B, transaction: 2, content: Wire.bytes(UInt32(1)))
        + Wire.container(.command, code: 0x1015, transaction: 3, content: Wire.bytes(UInt32(0x5001)))
    _ = say.withUnsafeBytes { write(fd, $0.baseAddress!, $0.count) }
    usleep(100_000)
    close(fd)
    check(cam.violations == ["asked to delete (100b)", "reads 5001"], "the simulated camera does not notice: \(cam.violations)")
    cam.shutDown()
}

// MARK: - What is written down

do {
    let folder = tmp.appendingPathComponent("logs")
    let cam = SimulatedCamera(name: "X-T30 II-1A2B", files: card)!
    var s = CameraSession.Settings()
    (s.host, s.port, s.settle) = ("127.0.0.1", cam.port, 0)
    let session = CameraSession(settings: s, log: SessionLog(folder: folder))
    try? session.open()
    _ = try? Copier(folder: URL(fileURLWithPath: "/dev/null/\(SessionLog.home)")).copy(1, from: session)
    session.log.write("in \(SessionLog.home)/Pictures")
    session.close()
    cam.shutDown()
    let text = files(folder).values.map { String(decoding: $0, as: UTF8.self) }.joined()
    check(text.contains("camera: X-T30 II-…") && text.contains("in ~/Pictures"), "the log: \(text.prefix(300))")
    // the simulated camera's own number is 5A sixteen times
    for private_ in ["1A2B", "5A 5A", SessionLog.home] { check(!text.contains(private_), "the log says «\(private_)»") }
}

// MARK: - Files

// What arrives may be anything (an open network, a false camera): it is judged without falling over
do {
    func be(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) } }
    let u = tmp.appendingPathComponent("hostile"), lock = NSLock()
    try! Data(card[2]!.data.prefix(0x94) + [0xFF]).write(to: u)
    // a preview of one byte at the very end of the file
    var end = Array(card[2]!.data.prefix(0x94)) + [0xFF]
    for at in [0x54, 0x5C, 0x64] { end.replaceSubrange(at..<at + 8, with: be(0x94) + be(1)) }
    try! Data(end).write(to: u)
    check(FileCheck.raf(u) != nil, "a RAF without a preview passes")
    // a JPEG that says it is 30,000 × 30,000, long enough for macOS to believe it (a short one, it does not open)
    var huge: [UInt8] = Array(small.dropLast(2)) + [UInt8](repeating: 0x55, count: 4_000_000) + [0xFF, 0xD9]
    let sof = huge.indices.first { huge[$0] == 0xFF && [0xC0, 0xC1, 0xC2].contains(huge[$0 + 1]) }!
    huge.replaceSubrange(sof + 5..<sof + 9, with: [0x75, 0x30, 0x75, 0x30])
    try! Data(huge).write(to: u)
    check(FileCheck.jpeg(u) == "it says it is larger than any photo", "a photo of 900 million pixels is opened: \(FileCheck.jpeg(u) ?? "good")")
    check(FileCheck.isSmall(Data(small)) && !FileCheck.isSmall(Data(huge)), "a miniature of 900 million pixels is opened")
    // a film of empty boxes, for ever
    try! Data((0..<200_000).flatMap { _ in be(8) + Array("free".utf8) }).write(to: u)
    check(FileCheck.atoms(u) == "it is not a film", "a film of 200,000 boxes")
    let good = [Array(card[2]!.data.prefix(3000)), Array(card[3]!.data.prefix(3000)), small], seeds = (0..<600).map { _ in rng.next() }
    DispatchQueue.concurrentPerform(iterations: seeds.count) { k in
        var r = Rng(s: seeds[k]), b = good[k % 3]
        for _ in 0..<r.int(1...12) { b[r.int(0...min(b.count - 1, 0x80))] = [0, 0xFF, 0x7F, UInt8(r.int(0...255))][r.int(0...3)] }
        if r.bool() { b = Array(b.prefix(r.int(0...b.count))) }
        let f = tmp.appendingPathComponent("hostile-\(k)")
        try! Data(b).write(to: f)
        _ = (FileCheck.raf(f), FileCheck.atoms(f), FileCheck.jpeg(f), FileCheck.isSmall(Data(b)))
        let info = r.bytes(r.int(0...140))
        _ = (Item(handle: 1, info: info, realSize: true), CameraSession.events(info), CameraSession.list(info))
        try? FileManager.default.removeItem(at: f)
        lock.withLock { check(true, "") }
    }
}

do {
    func put(_ n: String, _ b: [UInt8]) -> URL { let u = tmp.appendingPathComponent(n); try! Data(b).write(to: u); return u }
    let r = card[2]!.data, m = card[3]!.data
    for (n, b) in [("a.JPG", photo), ("a.RAF", r), ("a.MOV", m), ("b.JPG", photo + [0, 0, 0]), ("a.XYZ", [1])] {
        check(FileCheck.problem(put(n, b), named: n) == nil, "\(n) is good: \(FileCheck.problem(put(n, b), named: n) ?? "")")
    }
    for (n, b) in [("c.JPG", Array(photo.dropLast(2))), ("c.JPG", Array(photo.prefix(photo.count / 2))), ("c.JPG", []), ("c.JPG", r),
                   ("c.RAF", Array(r.dropLast())), ("c.RAF", photo), ("c.RAF", []), ("c.MOV", Array(m.dropLast())), ("c.MOV", Array(m.prefix(1000))), ("c.MOV", photo)] {
        check(FileCheck.problem(put(n, b), named: n) != nil, "\(n) of \(b.count) bytes passes for good")
    }
    // the person's own photos, when there are some at hand: FUJILINK_REAL=folder
    if let real = ProcessInfo.processInfo.environment["FUJILINK_REAL"] {
        var n = 0
        for case let f as URL in FileManager.default.enumerator(at: URL(fileURLWithPath: real), includingPropertiesForKeys: nil) ?? .init()
        where ["jpg", "raf", "mov", "mp4"].contains(f.pathExtension.lowercased()) && n < 200 {
            n += 1
            if let p = FileCheck.problem(f, named: f.lastPathComponent) { check(false, "\(f.lastPathComponent): \(p)") }
        }
        print("real files looked at: \(n)")
    }
}

// MARK: - The camera leaves and comes back

sendingCore()
pairingCore()
locatingCore()
if only != "core" { inTheWindow(pairing); inTheWindow(locating); inTheWindow(returning); inTheWindow(cable); inTheWindow(inside); inTheWindow(sending) }

// MARK: - Words

do {
    let (en, es) = (Tx.tables[0], Tx.tables[1])
    check(Set(en.keys) == Set(es.keys), "words in one language only: \(Set(en.keys).symmetricDifference(es.keys).sorted())")
    // a sentence with one hole more or less than its translation would crash or print nonsense
    func holes(_ s: String) -> [String] {
        let r = try! NSRegularExpression(pattern: "%[a-z@]")
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
    }
    for (k, v) in en { check(holes(v) == holes(es[k] ?? ""), "\(k): \(holes(v)) and \(holes(es[k] ?? ""))") }
    let suite = "fujilink-checks-\(getpid())", d = UserDefaults(suiteName: suite)!
    check(Tx.language(in: d) == .en, "it does not start in English")
    let all: [Error] = [LinkError.cannotConnect("x"), LinkError.notACamera, LinkError.refusedUs(0x2019), LinkError.timedOut("OK on the camera"), LinkError.timedOut("read"),
                        LinkError.closed, LinkError.garbled("x"), LinkError.answered(0x2002, "x"), LinkError.forbidden("x"), LinkError.cancelled,
                        CopyError.damaged("DSCF1.JPG", "x"), CopyError.noRoom("DSCF1.JPG"), CopyError.disk("full")]
    for l in Language.allCases {
        d.set(l.rawValue, forKey: Tx.languageKey)
        let said = all.map { Tx.say($0, in: d) }
        check(Set(said).count == all.count, "two problems are told with the same words in \(l)")
        for (e, s) in zip(all, said) { check(s.count > 6 && !s.contains("FujilinkKit") && !s.contains("%"), "\(e) is told as «\(s)»") }
    }
    d.removePersistentDomain(forName: suite)
}

finish()
