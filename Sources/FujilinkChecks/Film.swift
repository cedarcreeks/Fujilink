// `FujilinkChecks --film FILE.mp4 [es]`: the short film of the presentation page. It is the real window, driven through the same calls as
// its buttons against the simulated camera, with made-up photos: nobody's appear.
import AppKit
import AVFoundation
import FujilinkKit
import FujilinkUI
import SwiftUI

@MainActor
private final class Film {
    static let size = CGSize(width: 1280, height: 800), rate = 25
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
                                                                       AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 900_000, AVVideoMaxKeyFrameIntervalKey: 100]])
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
        let paper = NSColor(srgbRed: 0.984, green: 0.969, blue: 0.941, alpha: 1), clay = NSColor(srgbRed: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255, alpha: 1)
        let ink = NSColor(srgbRed: 0.133, green: 0.114, blue: 0.102, alpha: 1)
        c.setFillColor(paper.cgColor)
        c.fill(CGRect(origin: .zero, size: Self.size))
        if let (a, b) = card {
            if let i = NSImage(contentsOf: URL(fileURLWithPath: "brand/icon_1024.png")) { i.draw(in: .init(x: 540, y: 440, width: 200, height: 200)) }
            text(a, 54, .bold, ink, y: 340)
            text(b, 28, .medium, clay, y: 280)
            return
        }
        text(words, 34, .bold, ink, y: 718)
        guard let v = window.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r)
        let box = CGRect(x: 100, y: 36, width: 1080, height: 660), path = CGPath(roundedRect: box, cornerWidth: 14, cornerHeight: 14, transform: nil), scale = box.width / v.bounds.width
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
    // without RAF files: a real X-T30 II refuses them over its Wi-Fi
    let cam = SimulatedCamera(files: SampleCard.files().filter { !$0.value.name.hasSuffix("RAF") }, behaviour: how)!, m = LinkModel()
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

/// `FujilinkChecks --picture FILE.png [es]`: the window of the page and of the README, with five photos chosen. No RAF among them, because an
/// X-T30 II does not give them over its Wi-Fi. Without 8920 either: its made-up hour is earlier than 8916's, and it looked badly ordered.
@MainActor
func picture(_ out: URL, spanish: Bool) async {
    let before = UserDefaults.standard.string(forKey: Tx.languageKey)
    UserDefaults.standard.set(spanish ? "es" : "en", forKey: Tx.languageKey)
    defer { UserDefaults.standard.set(before, forKey: Tx.languageKey) }
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.appearance = NSAppearance(named: .aqua)
    let cam = SimulatedCamera(files: SampleCard.files().filter { !$0.value.name.hasSuffix("RAF") && $0.value.name != "DSCF8920.JPG" })!, m = LinkModel()
    (m.keepsSettings, m.logFolder, m.folder) = (false, nil, URL(fileURLWithPath: SessionLog.home).appendingPathComponent("Pictures/Fujilink"))
    (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", cam.port, 0.2, 0.1)
    let size = CGSize(width: 860, height: 540)
    let w = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let v = NSHostingView(rootView: LinkView(model: m).tint(Color(.sRGB, red: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255)))
    w.contentView = v
    w.setContentSize(size)
    w.orderBack(nil)
    await m.connect()
    m.selection = Set(m.rows.prefix(5).map(\.id))
    // the miniatures arrive one by one: it waits for all that are seen
    let drawn = { m.rows.filter { $0.thumbnail != nil }.count }
    for _ in 0..<100 where drawn() < min(15, m.rows.count) { try? await Task.sleep(for: .milliseconds(100)) }
    try? await Task.sleep(for: .milliseconds(500))
    guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return check(false, "no picture") }
    r.size = size
    v.cacheDisplay(in: v.bounds, to: r)
    check((try? r.representation(using: .png, properties: [:])?.write(to: out)) != nil && m.selection.count == 5 && m.problem == nil, "the picture: \(m.problem ?? "")")
    print("picture: \(r.pixelsWide) × \(r.pixelsHigh), \(drawn()) miniatures")
    w.close()
    await m.disconnect()
    cam.shutDown()
}
private func contentsOf(_ u: URL) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).filter { !$0.hasPrefix(".") }.count }
