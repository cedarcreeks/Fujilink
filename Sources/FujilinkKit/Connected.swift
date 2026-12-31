import Foundation
import ImageCaptureCore

/// A camera or a card that is connected to the Mac.
public struct Connected: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
}

/// The cameras and cards connected to the Mac, as macOS tells of them (it is what Image Capture uses). Only for the main thread.
///
/// A Fujifilm camera is a card reader when its menu says so (USB CARD READER). Of what else may be connected, only cards: neither
/// phones nor other cameras, which are not cards but programs that one talks to.
public final class ConnectedDevices: NSObject, ICDeviceBrowserDelegate {
    public private(set) var list: [Connected] = []
    public var onChange: () -> Void = {}
    private let browser = ICDeviceBrowser()
    private var devices: [String: ICCameraDevice] = [:]
    private var started = false

    public func start() {
        if started { return }
        started = true
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue) ?? .camera
        browser.start()
    }

    /// Nil if it is no longer there. `named`: a card taken out and put back may be another for macOS.
    public func session(_ id: String, named: String? = nil, log: SessionLog) -> CardSession? {
        let again = devices[id] ?? list.first { $0.name == named }.flatMap { devices[$0.id] }
        return again.map { CardSession(ImageCaptureCard($0), log: log) }
    }

    static func isOne(transport: String?, vendor: Int) -> Bool { vendor == 0x04CB || vendor != 0x05AC && transport == ICDeviceTransport.transportTypeMassStorage.rawValue }

    public func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let c = device as? ICCameraDevice, Self.isOne(transport: device.transportType, vendor: Int(device.usbVendorID)) else { return }
        let id: String = device.persistentIDString ?? device.uuidString ?? device.name ?? ""
        devices[id] = c
        list.removeAll { $0.id == id }
        list.append(Connected(id: id, name: device.name ?? "USB"))
        onChange()
    }

    public func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        for (id, d) in devices where d === device {
            devices[id] = nil
            list.removeAll { $0.id == id }
        }
        onChange()
    }
}

/// An answer that comes in another thread. On the main one, waiting lets it go on working: macOS answers there.
private final class Reply<T>: @unchecked Sendable {
    private let lock = NSLock(), here = DispatchSemaphore(value: 0)
    private var value: Result<T, Error>?

    func give(_ r: Result<T, Error>) {
        lock.lock()
        if value == nil { value = r }
        lock.unlock()
        here.signal()
    }
    func wait(_ seconds: TimeInterval, _ what: String, _ giveUp: () throws -> Void) throws -> T {
        let until = Date() + seconds
        while true {
            lock.lock()
            let v = value
            lock.unlock()
            if let v { return try v.get() }
            try giveUp()
            guard until.timeIntervalSinceNow > 0 else { throw LinkError.timedOut(what) }
            if Thread.isMainThread { RunLoop.main.run(mode: .default, before: Date() + 0.02) } else { _ = here.wait(timeout: .now() + 0.05) }
        }
    }
}

/// A card through ImageCaptureCore. That interface can also delete, rename, take photos and send any order to a camera. Of its
/// requests, four are used, all of them here: open, list and miniature, read, and close; `scripts/verify.sh` fails with any other.
final class ImageCaptureCard: NSObject, CardDevice, ICCameraDeviceDelegate, @unchecked Sendable {
    let name: String
    private let device: ICCameraDevice
    private let lock = NSLock()
    private var gone = false, files: [ICCameraFile] = [], catalogue: Reply<Void>?, done = 0

    init(_ device: ICCameraDevice) { (self.device, name) = (device, device.name ?? "USB") }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    private func onMain(_ body: @escaping () -> Void) { if Thread.isMainThread { body() } else { DispatchQueue.main.async(execute: body) } }
    private func giveUp(_ stop: Stop) throws {
        if locked({ gone }) { throw LinkError.unplugged }
        if stop.isSet { throw LinkError.cancelled }
    }

    /// ImageCaptureCore's `ICEnumerationPrioritizeSpeed`, which its headers do not have. A macOS that did not know it would take its time, as before.
    private static let quick = ICSessionOptions(rawValue: "ICEnumerationPrioritizeSpeed")

    func list(_ stop: Stop, progress: (Int) -> Void) throws -> [CardFile] {
        // one that has just been closed takes a moment
        let free = Reply<Void>()
        func look() { if device.hasOpenSession { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { look() } } else { free.give(.success(())) } }
        onMain(look)
        try free.wait(10, "closing the card") { try giveUp(stop) }
        let all = Reply<Void>()
        locked { (catalogue, done) = (all, 0) }
        var said = 0
        progress(said)
        // With `quick`, macOS does not read the beginning of every photo before telling of it. With an X-T30 II on its cable and 1,268
        // files, the list went from 28 s to less than one; what it leaves out comes with each miniature.
        onMain {
            self.device.delegate = self
            self.device.requestOpenSession(options: [Self.quick: true]) { e in if let e { all.give(.failure(LinkError.unreadable(e.localizedDescription))) } }
        }
        // the first time after plugging it in, the camera itself takes half a minute to tell of them
        try all.wait(300, "the list of the card") {
            try giveUp(stop)
            let now = locked { done }
            if now > said { said = now; progress(now) }
        }
        let found = Reply<[CardFile]>()
        onMain {
            let files = (self.device.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
            self.locked { self.files = files }
            found.give(.success(files.map {
                CardFile(name: $0.name ?? "", size: Int($0.fileSize), date: $0.creationDate, pixels: (UInt32(clamping: $0.width), UInt32(clamping: $0.height)))
            }))
        }
        return try found.wait(60, "the list of the card") { try giveUp(stop) }
    }

    func thumbnail(_ n: Int, _ stop: Stop) throws -> (data: Data?, orientation: Int) {
        let f = locked { files[n] }, r = Reply<Data?>()
        f.requestThumbnailData(options: [.imageSourceThumbnailMaxPixelSize: 320]) { d, _ in r.give(.success(d)) }
        let d: Data?
        do { d = try r.wait(20, "a miniature") { try giveUp(stop) } } catch LinkError.timedOut { d = nil }
        return (d, Int(f.orientation.rawValue))
    }

    func bytes(_ n: Int, from: Int, count: Int, _ stop: Stop) throws -> Data {
        let f = locked { files[n] }, r = Reply<Data>()
        f.requestReadData(atOffset: off_t(from), length: off_t(count)) { d, e in
            r.give(d.map { .success($0) } ?? .failure(LinkError.unreadable(e?.localizedDescription ?? "no data")))
        }
        // not even `stop` leaves a reading halfway: it is a piece
        do { return try r.wait(60, "a piece") { if locked({ gone }) { throw LinkError.unplugged } } } catch LinkError.unreadable(let why) {
            // the news that the card is gone may come after the reading that fails because of it
            Thread.sleep(forTimeInterval: 0.3)
            if !isThere() { throw LinkError.unplugged }
            throw CopyError.damaged(f.name ?? "", why)
        }
    }

    func isThere() -> Bool { !locked { gone } }

    /// Does not wait: on the way out of the app nobody would answer.
    func close() { DispatchQueue.main.async { [device] in if device.hasOpenSession { device.requestCloseSession(options: nil) { _ in } } } }

    // MARK: What macOS tells, on the main thread

    private func left() { locked { gone = true } }
    func didRemove(_ device: ICDevice) { left() }
    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) { if let error { locked { catalogue }?.give(.failure(LinkError.unreadable(error.localizedDescription))) } }
    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { locked { catalogue }?.give(.success(())) }
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) { let n = Int(camera.contentCatalogPercentCompleted); locked { done = min(n, 100) } }
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

/// A card that is not there, for trying what happens when one is taken out in the middle.
final class SimulatedCard: CardDevice, @unchecked Sendable {
    let name = "FUJITEST"
    private let lock = NSLock()
    private var files: [SimulatedCamera.File]
    /// After so many bytes it is taken out; nil, never.
    private var leavesAfter: Int?
    /// Names of files that cannot be read.
    private let broken: Set<String>
    private(set) var given = 0, asked: [String] = []
    func takeOut() { locked { leavesAfter = 0 } }

    init(_ files: [SimulatedCamera.File], leavesAfter: Int? = nil, broken: Set<String> = []) { (self.files, self.leavesAfter, self.broken) = (files, leavesAfter, broken) }

    private func locked<T>(_ body: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try body() }
    func isThere() -> Bool { locked { leavesAfter.map { given < $0 } ?? true } }
    private func there() throws { if !(leavesAfter.map { given < $0 } ?? true) { throw LinkError.unplugged } }

    func list(_ stop: Stop, progress: (Int) -> Void) throws -> [CardFile] {
        progress(50)
        return try locked {
            try there()
            return files.map { CardFile(name: $0.name, size: $0.data.count, date: Item.date($0.date), pixels: ($0.width, $0.height)) }
        }
    }
    func thumbnail(_ n: Int, _ stop: Stop) throws -> (data: Data?, orientation: Int) { try locked { try there(); return (Data(files[n].thumbnail), files[n].orientation) } }
    func bytes(_ n: Int, from: Int, count: Int, _ stop: Stop) throws -> Data {
        try locked {
            try there()
            let f = files[n]
            asked.append("\(f.name) \(from)")
            if broken.contains(f.name) { throw CopyError.damaged(f.name, "it cannot be read") }
            let d = Data(f.data[min(from, f.data.count)..<min(from + count, f.data.count)])
            given += d.count
            try there()
            return d
        }
    }
    func close() {}
}
