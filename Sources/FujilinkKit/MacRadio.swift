import CoreBluetooth
import Foundation

/// The Mac's Bluetooth. macOS asks the person whether Fujilink may use it the first time that one of these is made, so it is made
/// when they press the button, not before. Everything that macOS tells comes in a queue of its own; whoever asks waits.
final class MacRadio: NSObject, RadioLink, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "fujilink.bluetooth"), news = NSCondition()
    private var central: CBCentralManager!
    /// What macOS shows the person when it asks them. It ends an app that uses Bluetooth without having it: a program that hosts this
    /// window, or the one run from the terminal.
    static var mayAsk: Bool { Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil }
    private var camera: CBPeripheral?, words: [Radio.Word: CBCharacteristic] = [:]
    private var found: (Paired, Radio.Kind)?, looking = false
    /// What each question is waiting for. All of these are looked at with `news` taken.
    private var connected = false, dropped = false, discovered = false, pending = 0, answers: [Radio.Word: Result<[UInt8], Error>] = [:], said: [[UInt8]] = []

    override init() {
        super.init()
        if Self.mayAsk { central = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: true]) }
    }

    private func change(_ body: () -> Void) { news.lock(); body(); news.broadcast(); news.unlock() }
    /// Waits until `what` gives something.
    private func wait<T>(_ seconds: TimeInterval, _ stop: Stop, untilDropped: Bool = true, _ what: () throws -> T?) throws -> T? {
        let until = Date() + seconds
        news.lock()
        defer { news.unlock() }
        while true {
            if let v = try what() { return v }
            if untilDropped, dropped { throw RadioError.dropped }
            if stop.isSet { throw LinkError.cancelled }
            if until.timeIntervalSinceNow <= 0 { return nil }
            _ = news.wait(until: min(until, Date() + 0.1))
        }
    }
    private func ready(_ stop: Stop) throws {
        if central == nil { throw RadioError.notAllowed }
        let on: Bool? = try wait(60, stop, untilDropped: false) {
            switch central.state {
            case .poweredOn: return true
            case .poweredOff, .unsupported: throw RadioError.off
            case .unauthorized: throw RadioError.notAllowed
            default: return nil  // the person is still being asked
            }
        }
        if on == nil { throw RadioError.notAllowed }
    }

    // MARK: What is asked of it

    func find(_ seconds: TimeInterval, _ stop: Stop) throws -> (camera: Paired, kind: Radio.Kind) {
        try ready(stop)
        change { (found, looking) = (nil, true) }
        // by its maker: no service is announced by all of them
        queue.async { self.central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]) }
        defer {
            change { looking = false }
            queue.async { self.central.stopScan() }
        }
        guard let f = try wait(seconds, stop, untilDropped: false, { found }) else { throw RadioError.nobody }
        return f
    }

    func connect(_ paired: Paired, _ seconds: TimeInterval, _ stop: Stop) throws {
        try ready(stop)
        guard let p = central.retrievePeripherals(withIdentifiers: [paired.id]).first else { throw RadioError.forgotten }
        change { (connected, dropped, discovered, pending, answers, said, words, camera) = (false, false, false, 0, [:], [], [:], p) }
        queue.async { p.delegate = self; self.central.connect(p) }
        do {
            guard try wait(seconds, stop, { connected ? true : nil }) != nil else { throw RadioError.nobody }
            queue.async { p.discoverServices(nil) }
            guard try wait(30, stop, { discovered ? true : nil }) != nil else { throw RadioError.refused("it does not say what it can do") }
        } catch {
            queue.async { self.central.cancelPeripheralConnection(p) }
            throw error
        }
    }

    func has(_ word: Radio.Word) -> Bool { news.lock(); defer { news.unlock() }; return words[word] != nil }

    private func ask(_ word: Radio.Word, _ stop: Stop, _ seconds: TimeInterval = 20, silence: RadioError? = nil, _ body: @escaping (CBPeripheral, CBCharacteristic) -> Void) throws -> [UInt8] {
        news.lock()
        let (p, c) = (camera, words[word])
        answers[word] = nil
        news.unlock()
        guard let p, let c else { throw RadioError.refused("it has no \(word)") }
        queue.async { body(p, c) }
        guard let a = try wait(seconds, stop, { answers[word] }) else { throw silence ?? RadioError.refused("no answer about \(word)") }
        return try a.get()
    }
    /// While macOS shows the person the number, it may say nothing at all instead of saying that it cannot yet.
    func read(_ word: Radio.Word, _ stop: Stop) throws -> [UInt8] { try ask(word, stop, 5, silence: .comparing) { $0.readValue(for: $1) } }
    func write(_ word: String, _ bytes: [UInt8], _ stop: Stop) throws {
        guard let w = Radio.Word(rawValue: word) else { throw RadioError.forbidden(word) }
        _ = try ask(w, stop) { $0.writeValue(Data(bytes), for: $1, type: .withResponse) }
    }
    func listen(_ word: Radio.Word, _ stop: Stop) throws { _ = try ask(word, stop) { $0.setNotifyValue(true, for: $1) } }
    func next(_ seconds: TimeInterval, _ stop: Stop) throws -> [UInt8]? { try wait(seconds, stop) { said.isEmpty ? nil : said.removeFirst() } }

    func drop() {
        news.lock()
        let p = camera
        camera = nil
        news.unlock()
        if let p { queue.async { self.central.cancelPeripheralConnection(p) } }
    }

    // MARK: What macOS tells

    private static func say(_ e: Error?) -> Error? {
        guard let e else { return nil }
        switch e {
        case CBATTError.insufficientEncryption, CBATTError.insufficientAuthentication, CBATTError.insufficientAuthorization: return RadioError.comparing
        // the camera hangs up as soon as the numbers are accepted, and what was being asked ends with this
        case CBError.peripheralDisconnected, CBError.notConnected, CBError.connectionTimeout: return RadioError.dropped
        case CBError.peerRemovedPairingInformation, CBError.encryptionTimedOut: return RadioError.forgotten
        default: return RadioError.refused(e.localizedDescription)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) { change { if central.state != .poweredOn { dropped = true } } }
    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
        guard let d = a[CBAdvertisementDataManufacturerDataKey] as? Data, let k = Radio.kind([UInt8](d)) else { return }
        // «1A2BX100VI-1A2B»: what is left after its own mark, which is said twice
        let full = (a[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        change { if looking, found == nil { found = (Paired(id: p.identifier, name: Radio.model(full)), k); camera = p } }
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) { change { connected = true } }
    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { change { dropped = true } }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { change { if p === camera { dropped = true } } }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let s = p.services ?? []
        change { pending = s.count; discovered = s.isEmpty }
        s.forEach { p.discoverCharacteristics(nil, for: $0) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        change {
            for c in s.characteristics ?? [] { if let w = Radio.Word(rawValue: c.uuid.uuidString.uppercased()) { words[w] = c } }
            pending -= 1
            discovered = pending <= 0
        }
    }
    private func answer(_ c: CBCharacteristic, _ e: Error?, _ v: [UInt8]) {
        guard let w = Radio.Word(rawValue: c.uuid.uuidString.uppercased()) else { return }
        change { answers[w] = Self.say(e).map { .failure($0) } ?? .success(v) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        let v = [UInt8](c.value ?? Data())
        // only one word is listened to, and it is never read
        if c.uuid.uuidString.uppercased() == Radio.Word.access.rawValue { if error == nil { change { said.append(v) } } } else { answer(c, error, v) }
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) { answer(c, error, []) }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) { answer(c, error, []) }
}
