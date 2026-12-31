import CoreGraphics
import Foundation
import ImageIO

/// A made-up card for the simulated camera: gradients with a horizon, as photos, two RAWs and a film. For trying the app
/// and its tests without a camera.
public enum SampleCard {
    /// `upright`: of a camera held on its side. The pixels lie down, and EXIF says how to turn them.
    /// `taken`: what its EXIF says, with an X-T30 II's words («2026:12:22 16:14:29», «+02:00»).
    public static func jpeg(_ width: Int, _ height: Int, hue: Double, upright: Bool = false, taken: (String, String)? = nil) -> [UInt8] {
        let (w, h) = upright ? (height, width) : (width, height)
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        if upright { c.translateBy(x: 0, y: Double(w)); c.rotate(by: -.pi / 2) }
        func colour(_ s: Double, _ v: Double, _ dh: Double = 0) -> CGColor {
            // hue, saturation and value to red, green and blue
            let k = { (n: Double) in (n + (hue + dh) * 6).truncatingRemainder(dividingBy: 6) }
            let f = { (n: Double) in v - v * s * max(0, min(k(n), 4 - k(n), 1)) }
            return CGColor(srgbRed: f(5), green: f(3), blue: f(1), alpha: 1)
        }
        let sky = CGGradient(colorsSpace: nil, colors: [colour(0.25, 0.95, 0.08), colour(0.6, 0.7)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(sky, start: CGPoint(x: 0, y: Double(h) * 0.35), end: CGPoint(x: 0, y: Double(h)), options: [.drawsBeforeStartLocation])
        c.setFillColor(colour(0.5, 0.28))
        c.move(to: .zero)
        for x in stride(from: 0, through: w, by: max(1, w / 60)) {
            c.addLine(to: CGPoint(x: Double(x), y: Double(h) * (0.3 + 0.06 * sin(Double(x) / Double(w) * 9 + hue * 20))))
        }
        c.addLine(to: CGPoint(x: w, y: 0))
        c.fillPath()
        let d = NSMutableData()
        let dest = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.9, kCGImagePropertyOrientation: upright ? 8 : 1,
                    kCGImagePropertyExifDictionary: taken.map { [kCGImagePropertyExifDateTimeOriginal: $0.0, kCGImagePropertyExifOffsetTimeOriginal: $0.1] } ?? [:]] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return [UInt8](d as Data)
    }

    /// The outside of a RAF: its header and a preview; the sensor's data are not a photo.
    public static func raf(preview: [UInt8], sensor: [UInt8]) -> [UInt8] {
        func be(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) } }
        let head = 0x94, notes = 100
        var b = Array("FUJIFILMCCD-RAW 0201FF000000".utf8)
        b += [UInt8](repeating: 0, count: 0x54 - b.count)
        for n in [head, preview.count, head + preview.count, notes, head + preview.count + notes, sensor.count] { b += be(n) }
        b += [UInt8](repeating: 0, count: head - b.count)
        return b + preview + [UInt8](repeating: 9, count: notes) + sensor
    }

    /// It says that it lasts 12.48 s, and has a miniature where Fujifilm puts it.
    public static func film(_ data: [UInt8], miniature: [UInt8] = []) -> [UInt8] {
        func be(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) } }
        func box(_ k: String, _ d: [UInt8]) -> [UInt8] { be(d.count + 8) + Array(k.utf8) + d }
        let head = box("mvhd", [UInt8](repeating: 0, count: 12) + be(30_000) + be(374_374) + [UInt8](repeating: 0, count: 80))
        return box("ftyp", Array("qt  ".utf8)) + box("mdat", data) + box("moov", head + box("udta", box("MVTG", be(0) + miniature)))
    }

    public static func files(_ count: Int = 24) -> [UInt32: SimulatedCamera.File] {
        var out: [UInt32: SimulatedCamera.File] = [:]
        for n in 1...count {
            let hue = Double(n * 37 % 100) / 100, upright = n % 5 == 2, photo = jpeg(1200, 800, hue: hue, upright: upright)
            let mini = jpeg(160, 120, hue: hue, upright: upright)
            let day = String(format: "202612%02dT1%d%02d00", 18 + (n - 1) * 5 / count, n % 10, n % 60)
            var name = String(format: "DSCF%04d.JPG", 8900 + n), data = photo
            let noise = { (k: Int) in (0..<k).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ n) } }
            if n % 8 == 3 { (name, data) = (String(format: "DSCF%04d.RAF", 8900 + n), raf(preview: jpeg(300, 200, hue: hue), sensor: noise(6_000_000))) }
            if n == 6 { (name, data) = (String(format: "DSCF%04d.MOV", 8900 + n), film(noise(9_000_000), miniature: mini)) }
            // the newest is number 1, as on an X-T30 II
            out[UInt32(count + 1 - n)] = .init(name: name, date: day, data: data, thumbnail: mini, width: 1200, height: 800, orientation: upright ? 8 : 1)
        }
        return out
    }
}
