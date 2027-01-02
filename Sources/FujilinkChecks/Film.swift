// `FujilinkChecks --film FILE.mp4 [es]`: the short film of the presentation page. It is the real window, driven through the same calls as
// its buttons against the simulated camera, with free photos (NOTICE.md): nobody's own appear.
import AppKit
import AVFoundation
@testable import FujilinkKit
import FujilinkUI
import SwiftUI

@MainActor
private final class Film {
    static let size = CGSize(width: 1280, height: 860), rate = 25
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var frames = 0
    let window: NSWindow
    var words = "", card: (String, String)?
    /// Where the pointer would be, in the window's points from its top left corner: a circle shows what is being pressed.
    var press: CGPoint?

    init(_ url: URL, _ view: some View) throws {
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
                                                                       AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_500_000, AVVideoMaxKeyFrameIntervalKey: 100]])
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Self.size.width, kCVPixelBufferHeightKey as String: Self.size.height])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        window = NSWindow(contentRect: .init(x: 0, y: 0, width: 960, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(.init(width: 960, height: 600))
        window.orderBack(nil)
    }

    /// Goes on for some seconds, a frame each time, while the window does what it is doing.
    func roll(_ seconds: Double) async {
        for _ in 0..<Int(seconds * Double(Self.rate)) {
            try? await Task.sleep(for: .milliseconds(1000 / Self.rate))
            frame()
        }
    }
    private func frame() {
        while !input.isReadyForMoreMediaData { usleep(500) }
        var b: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &b)
        guard let b else { return }
        CVPixelBufferLockBaseAddress(b, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: Int(Self.size.width), height: Int(Self.size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b),
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
        CVPixelBufferUnlockBaseAddress(b, [])
        adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(Self.rate)))
        frames += 1
    }
    private func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ colour: NSColor, y: CGFloat) {
        let base = NSFont.systemFont(ofSize: size, weight: weight), f = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: colour])
        a.draw(at: .init(x: (Self.size.width - a.size().width) / 2, y: y))
    }
    private func draw(_ c: CGContext) {
        let light = NSColor(srgbRed: 1, green: 0.973, blue: 0.933, alpha: 1), clay = NSColor(srgbRed: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255, alpha: 1)
        // the wood of the icon: it looks the same on the page's light paper and on its dark one
        let wood = CGGradient(colorsSpace: nil, colors: [CGColor(srgbRed: 0.60, green: 0.36, blue: 0.21, alpha: 1), CGColor(srgbRed: 0.33, green: 0.18, blue: 0.10, alpha: 1)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(wood, start: CGPoint(x: 0, y: Self.size.height), end: CGPoint(x: Self.size.width, y: 0), options: [])
        if let (a, b) = card {
            if let i = NSImage(contentsOf: URL(fileURLWithPath: "brand/icon_1024.png")) { i.draw(in: .init(x: 540, y: 470, width: 200, height: 200)) }
            text(a, 54, .bold, light, y: 370)
            text(b, 28, .medium, light, y: 310)
            return
        }
        text(words, 36, .bold, light, y: 768)
        guard let v = window.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r)
        let box = CGRect(x: 80, y: 44, width: 1120, height: 700), path = CGPath(roundedRect: box, cornerWidth: 14, cornerHeight: 14, transform: nil), scale = box.width / v.bounds.width
        c.saveGState()
        c.setShadow(offset: .init(width: 0, height: -6), blur: 24, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        c.addPath(path); c.setFillColor(.white); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path); c.clip()
        c.interpolationQuality = .high
        if let i = r.cgImage { c.draw(i, in: .init(x: box.minX, y: box.maxY - v.bounds.height * scale, width: box.width, height: v.bounds.height * scale)) }
        c.restoreGState()
        if let p = press {
            c.setFillColor(clay.withAlphaComponent(0.35).cgColor)
            c.fillEllipse(in: .init(x: box.minX + p.x * scale - 22, y: box.maxY - p.y * scale - 22, width: 44, height: 44))
        }
    }
    func end() async -> Double {
        input.markAsFinished()
        await writer.finishWriting()
        window.close()
        return Double(frames) / Double(Self.rate)
    }
}

/// The card of the pictures and the film: the photos of brand/photos, free ones (NOTICE.md), as an X-T30 II tells of them over its Wi-Fi: the
/// newest first, miniatures of 160 points, the upright ones lying down, and no RAF, which it refuses. One of them goes as a film.
func demoCard() -> [UInt32: SimulatedCamera.File] {
    func bytes(_ i: CGImage, _ way: Int = 1) -> [UInt8] {
        let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(to, i, [kCGImageDestinationLossyCompressionQuality: 0.9, kCGImagePropertyOrientation: way] as CFDictionary)
        CGImageDestinationFinalize(to)
        return [UInt8](d as Data)
    }
    let folder = URL(fileURLWithPath: "brand/photos")
    let all = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "jpg" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    var out: [UInt32: SimulatedCamera.File] = [:]
    for (k, u) in all.enumerated() {
        guard let d = try? Data(contentsOf: u), let s = CGImageSourceCreateWithData(d as CFData, nil),
              let photo = CGImageSourceCreateImageAtIndex(s, 0, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) else { continue }
        let mini = bytes(small), upright = u.deletingPathExtension().lastPathComponent.hasSuffix("v"), n = 9214 - k, isFilm = k == 5
        let day = String(format: "202612%02dT%02d%02d00", 30 - k / 6, 19 - k % 6, (53 - k * 7 % 50))
        out[UInt32(k + 1)] = .init(name: "DSCF\(n).\(isFilm ? "MOV" : "JPG")", date: day, data: isFilm ? SampleCard.film([UInt8](repeating: 7, count: 9_000_000), miniature: mini) : bytes(photo, upright ? 8 : 1),
                                   thumbnail: mini, width: 900, height: 600, orientation: upright ? 8 : 1)
    }
    return out
}

@MainActor
func film(_ out: URL, spanish: Bool) async {
    let say = spanish ? ["Las fotos de tu Fujifilm, en el Mac", "1. El Mac, en el wifi de la cámara", "2. Conectar, y OK en la cámara", "3. Elige tus fotos", "4. Cópialas, a tamaño completo", "Sólo lee tus fotos"]
        : ["Your Fujifilm's photos, on your Mac", "1. Join the camera's Wi-Fi", "2. Connect, and OK on the camera", "3. Choose your photos", "4. Copy them, at full size", "It only reads your photos"]
    let before = UserDefaults.standard.string(forKey: Tx.languageKey), folder = URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/\(spanish ? "Viaje" : "Trip")")
    // it is seen in the film; it goes away with it, and one that was there is not touched
    guard !FileManager.default.fileExists(atPath: folder.path) else { return check(false, "there is a \(folder.path) already") }
    UserDefaults.standard.set(spanish ? "es" : "en", forKey: Tx.languageKey)
    defer { UserDefaults.standard.set(before, forKey: Tx.languageKey) }
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.appearance = NSAppearance(named: .aqua)
    var how = SimulatedCamera.Behaviour()
    (how.waitsForOK, how.pause) = (24, 0.012)
    let cam = SimulatedCamera(files: demoCard(), behaviour: how)!, m = LinkModel()
    (m.keepsSettings, m.logFolder, m.folder) = (false, nil, folder)
    (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", cam.port, 0.2, 0.1)
    guard let f = try? Film(out, LinkView(model: m).tint(Color(.sRGB, red: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255))) else { return check(false, "the film cannot begin") }
    f.card = ("Fujilink", say[0])
    await f.roll(2.4)
    (f.card, f.words) = (nil, say[1])
    await f.roll(3)
    f.words = say[2]
    let opening = Task { await m.connect() }
    await f.roll(3)
    await opening.value
    f.words = say[3]
    await f.roll(1.6)
    // one after another, as a person does
    for r in m.rows.prefix(5) { m.selection.insert(r.id); await f.roll(0.45) }
    await f.roll(0.6)
    f.words = say[4]
    let copying = Task { await m.copy(m.rows.map(\.id).filter(m.selection.contains)) }
    await f.roll(3.6)
    await copying.value
    await f.roll(1.2)
    check(m.result.count > 0 && m.problem == nil && contentsOf(folder) == 5, "the film's copy: \(m.result), \(m.problem ?? ""), \(contentsOf(folder))")
    f.card = (say[5], "cedarcreeks.github.io/Fujilink")
    await f.roll(2.8)
    print("film: \(await f.end()) s, \((try? Data(contentsOf: out).count) ?? 0) bytes")
    await m.disconnect()
    cam.shutDown()
    try? FileManager.default.removeItem(at: folder)
}

/// The same photos as a card has them (`--write-card FOLDER --photos`): each with its RAF, and two films that last.
func photoCard(_ folder: URL) {
    for (k, f) in demoCard().sorted(by: { $0.key < $1.key }).map(\.value).enumerated() {
        let u = folder.appendingPathComponent(f.name).deletingPathExtension(), photo = CGImageSourceCreateWithData(Data(f.data) as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        var made: [URL] = []
        if k == 3 || f.name.hasSuffix("MOV") {
            let all = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "brand/photos"), includingPropertiesForKeys: nil))?.sorted { $0.path < $1.path } ?? []
            let i = CGImageSourceCreateWithURL(all[k] as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            made = [u.appendingPathExtension("MOV")]
            realFilm(made[0], i ?? photo, seconds: k == 3 ? 14 : 42)
        } else {
            made = [u.appendingPathExtension("JPG"), u.appendingPathExtension("RAF")]
            try! Data(f.data).write(to: made[0])
            // the preview of a camera's RAF has its own miniature inside; without it macOS is asked, and it says nothing of the first ones
            let preview = details(f.thumbnail, orientation: f.orientation, width: 900, height: 600, small: true)
            try! Data(SampleCard.raf(preview: preview, sensor: [UInt8](repeating: 9, count: 200_000))).write(to: made[1])
        }
        for m in made { try! FileManager.default.setAttributes([.creationDate: Item.date(f.date)!, .modificationDate: Item.date(f.date)!], ofItemAtPath: m.path) }
    }
}

/// `FujilinkChecks --pictures FOLDER [es] [dark] [--card NAME]`: the window as the page and the README show it: choosing, waiting for the camera
/// in the middle of a copy and, with a card mounted by `scripts/card.sh`, the RAF files and the films, with how long they last.
@MainActor
func pictures(_ out: URL, spanish: Bool, dark: Bool, card: String?) async {
    let before = UserDefaults.standard.string(forKey: Tx.languageKey), copies = URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/\(spanish ? "Viaje" : "Trip")")
    // it is seen in a picture; it goes away with it, and one that was there is not touched
    guard !FileManager.default.fileExists(atPath: copies.path) else { return check(false, "there is a \(copies.path) already") }
    UserDefaults.standard.set(spanish ? "es" : "en", forKey: Tx.languageKey)
    defer { UserDefaults.standard.set(before, forKey: Tx.languageKey) }
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    func until(_ seconds: Double, _ what: () -> Bool) async -> Bool {
        let end = Date() + seconds
        while !what() { if end.timeIntervalSinceNow < 0 { return false }; try? await Task.sleep(for: .milliseconds(20)) }
        return true
    }
    func window(_ m: LinkModel, _ size: CGSize) -> NSWindow {
        let w = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: LinkView(model: m).tint(Color(.sRGB, red: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255)).background(Color(nsColor: .windowBackgroundColor)))
        w.setContentSize(size)
        w.orderBack(nil)
        return w
    }
    func save(_ w: NSWindow, _ name: String) async {
        try? await Task.sleep(for: .milliseconds(500))
        guard let v = w.contentView, let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8,
                                                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return check(false, "no picture \(name)") }
        r.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: r)
        check((try? r.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))) != nil, "the picture \(name)")
    }
    func model(_ port: UInt16) -> LinkModel {
        let m = LinkModel()
        (m.keepsSettings, m.logFolder, m.folder) = (false, nil, URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/Fujilink"))
        (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", port, 0.2, 0.1)
        return m
    }

    // by Wi-Fi: five chosen
    var cam = SimulatedCamera(files: demoCard())!, m = model(cam.port), w = window(m, .init(width: 900, height: 560))
    await m.connect()
    // the miniatures arrive one by one
    check(await until(10) { m.rows.count == 15 && m.rows.allSatisfy { $0.thumbnail != nil } }, "the miniatures")
    m.selection = Set(m.rows.prefix(5).map(\.id))
    await save(w, "choosing")
    w.close()
    await m.disconnect()
    cam.shutDown()

    // the camera leaves in the middle
    var how = SimulatedCamera.Behaviour()
    (how.hangsUpAfterPieces, how.hangsUpVisits) = (6, 1)
    cam = SimulatedCamera(files: demoCard(), behaviour: how)!
    m = model(cam.port)
    w = window(m, .init(width: 900, height: 560))
    (m.folder, m.firstWait, m.patience) = (copies, 0.05, 20)
    var near = true
    m.onNetwork = { near }
    await m.connect()
    _ = await until(10) { m.rows.count == 15 && m.rows.allSatisfy { $0.thumbnail != nil } }
    near = false
    let going = Task { await m.copy(m.newOnes) }
    check(await until(10) { m.phase == .returning(.connecting) }, "the camera does not leave: \(m.phase)")
    await save(w, "waiting")
    near = true
    await going.value
    check(m.problem == nil && m.newOnes.isEmpty, "it does not go on: \(m.problem ?? "no problem"), \(m.rows.filter { !$0.already }.map { $0.item?.name ?? "?" }), \(m.result)")
    w.close()
    await m.disconnect()
    cam.shutDown()
    try? FileManager.default.removeItem(at: copies)

    if let card {
        m = model(9)
        w = window(m, .init(width: 900, height: 560))
        m.lookForCards()
        check(await until(15) { m.connected.contains { $0.name == card } }, "macOS does not tell of the card")
        if let c = m.connected.first(where: { $0.name == card }) { await m.connect(.cable(c)) }
        check(await until(25) { !m.rows.isEmpty && m.rows.allSatisfy { $0.thumbnail != nil } }, "the card's miniatures: without one, \(m.rows.filter { $0.thumbnail == nil }.map { $0.item?.name ?? "?" }) of \(m.rows.count)")
        m.selection = Set(m.rows.filter { $0.item?.kind == .raw }.prefix(3).map(\.id))
        await save(w, "card")
        w.close()
        await m.disconnect()
    }
}
private func contentsOf(_ u: URL) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).filter { !$0.hasPrefix(".") }.count }
