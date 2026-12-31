import CoreGraphics
import Foundation
import ImageIO

public enum Miniature {
    /// The camera's miniature as the photo is looked at. It comes as the sensor saw it, lying down, and 4:3 with black bars
    /// around photos of another shape: the bars go, and it is turned the way that the photo's details say.
    public static func upright(_ d: Data, of item: Item) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), var i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        let (w, h) = (Double(i.width), Double(i.height)), shape = item.shape ?? Double(item.pixels.width) / Double(max(1, item.pixels.height))
        if shape > 0.2, shape < 5, w > h {
            let (cw, ch) = (min(w, (h * shape).rounded()), min(h, (w / shape).rounded()))
            i = i.cropping(to: CGRect(x: ((w - cw) / 2).rounded(), y: ((h - ch) / 2).rounded(), width: cw, height: ch)) ?? i
        }
        // one that is already upright is left alone
        return i.width > i.height || item.orientation == 3 ? turned(i, item.orientation) : i
    }

    /// EXIF's numbers for a camera held upside down (3) or on either side (6, 8); the others do not come out of a camera.
    static func turned(_ i: CGImage, _ orientation: Int) -> CGImage {
        let (w, h) = (Double(i.width), Double(i.height)), side = orientation == 6 || orientation == 8
        guard side || orientation == 3,
              let c = CGContext(data: nil, width: side ? i.height : i.width, height: side ? i.width : i.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return i }
        let (x, y, angle) = orientation == 6 ? (0, w, -Double.pi / 2) : orientation == 8 ? (h, 0, .pi / 2) : (w, h, .pi)
        c.translateBy(x: x, y: y)
        c.rotate(by: angle)
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage() ?? i
    }
}
