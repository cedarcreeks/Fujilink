import Foundation

/// Recent cameras hide their Wi-Fi: they turn it on when a telephone that they know asks for it over Bluetooth, and tell it the
/// network's password. This is that request, and nothing more of what goes over Bluetooth: four things can be written, and none of
/// them is a setting of the camera, its clock, its location, its shutter or its firmware.
///
/// How it is done was worked out by the authors of fujikit, furble, fuji-bridge and libfuji (MIT License): docs/PROTOCOL.md.
enum Radio {
    /// What is read or listened to.
    enum Word: String, CaseIterable {
        case serial = "2A25"
        case network = "BF6DC9CF-3606-4EC9-A4C8-D77576E93EA4", password = "E809256A-915C-4967-92E8-53B7D4CAD213"
        case access = "A68E3F66-0FCC-4395-8D4C-AA980B5877FA"
        case identification = "F557D96B-8284-4667-8793-B971C1DECA2A"
        case key = "ABA356EB-9633-4E60-B73F-F52516DBD671", name = "85B9163E-62D1-49FF-A6F5-054B4630D4A1", function = "600655E6-3637-42F1-8FB2-44EFC5C63B13"
    }

    /// Everything that can be written.
    enum Order: Equatable {
        /// The four bytes that the camera announced when its owner told it to pair: how earlier cameras know who is speaking.
        case key([UInt8])
        /// With what name the camera keeps this Mac.
        case name
        /// The number that the camera has just given, marked as heard: the same, for recent ones.
        case identification([UInt8])
        /// «I want to see the photos»: it turns its Wi-Fi on.
        case seePhotos

        var word: Word {
            switch self {
            case .key: return .key
            case .name: return .name
            case .identification: return .identification
            case .seePhotos: return .function
            }
        }
        var bytes: [UInt8] {
            switch self {
            case let .key(k): return k
            case .name: return Array("Fujilink".utf8) + [0]
            case let .identification(n): return Array(n.prefix(3)) + [0x20]
            case .seePhotos: return [3, 0]
            }
        }
    }

    /// The last thing before the radio: looks at the bytes with a list of its own, in numbers, as `Firewall` does with the orders.
    struct Firewall {
        private var announced: [UInt8]?, number: [UInt8]?
        mutating func heard(announced k: [UInt8]) { announced = k }
        mutating func heard(_ word: String, _ v: [UInt8]) { if word.uppercased() == "F557D96B-8284-4667-8793-B971C1DECA2A" { number = v } }

        func refusal(_ word: String, _ b: [UInt8]) -> String? {
            let ok: Bool
            switch word.uppercased() {
            case "ABA356EB-9633-4E60-B73F-F52516DBD671": ok = b.count == 4 && b == announced
            case "85B9163E-62D1-49FF-A6F5-054B4630D4A1": ok = b == [70, 117, 106, 105, 108, 105, 110, 107, 0]
            case "F557D96B-8284-4667-8793-B971C1DECA2A": ok = b.count == 4 && b[3] == 0x20 && number?.count == 4 && number?.prefix(3) == b.prefix(3)
            case "600655E6-3637-42F1-8FB2-44EFC5C63B13": ok = b == [3, 0]
            default: ok = false
            }
            return ok ? nil : "\(word.prefix(8)) = \(Wire.hex(b))"
        }
    }

    /// How a camera shows itself: the number of its maker (04D8), and the kind of pairing. Nil if it is something else.
    enum Kind: Equatable { case key([UInt8]), bond }
    static func kind(_ maker: [UInt8]) -> Kind? {
        guard maker.count >= 3, maker[0] == 0xD8, maker[1] == 0x04 else { return nil }
        if maker[2] == 1 { return .bond }
        return maker[2] == 2 && maker.count >= 7 ? .key(Array(maker[3..<7])) : nil
    }

    /// The camera calls itself «1A2BX100VI-1A2B»: its model, between two copies of a mark of its own, which nobody needs to see.
    static func model(_ s: String) -> String {
        guard let dash = s.lastIndex(of: "-") else { return s }
        let mark = s[s.index(after: dash)...], rest = s[..<dash]
        guard !mark.isEmpty, rest.hasPrefix(mark), rest.count > mark.count else { return s }
        return String(rest.dropFirst(mark.count))
    }
}

/// A camera that this Mac has been paired with. What earlier cameras announced is kept to speak to them again.
public struct Paired: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    var key: [UInt8]?
}

/// The network that a camera has turned on.
public struct CameraNetwork: Equatable, Sendable {
    public let name: String
    /// Nil: it has none.
    public let password: String?
}

/// What is asked of the Mac's radio. Each call waits for its answer.
protocol RadioLink: AnyObject, Sendable {
    /// Until a camera appears whose owner has told it to pair.
    func find(_ seconds: TimeInterval, _ stop: Stop) throws -> (camera: Paired, kind: Radio.Kind)
    func connect(_ camera: Paired, _ seconds: TimeInterval, _ stop: Stop) throws
    func has(_ word: Radio.Word) -> Bool
    func read(_ word: Radio.Word, _ stop: Stop) throws -> [UInt8]
    func write(_ word: String, _ bytes: [UInt8], _ stop: Stop) throws
    /// From now on, what the camera says by itself of this.
    func listen(_ word: Radio.Word, _ stop: Stop) throws
    /// The next thing that it says, or nil if it says nothing in that time.
    func next(_ seconds: TimeInterval, _ stop: Stop) throws -> [UInt8]?
    func drop()
}

public enum RadioError: Error, Equatable, Sendable {
    /// Bluetooth is off, or macOS does not let Fujilink use it.
    case off, notAllowed
    case nobody
    /// The camera ended the connection.
    case dropped
    /// macOS is asking the person to compare the two numbers.
    case comparing
    case refused(String)
    /// The camera does not know this Mac any more, or macOS does not know the camera: pair again.
    case forgotten
    case busy
    case forbidden(String)
}

/// Asks a camera to turn its Wi-Fi on. The connection has to go on until the Mac is on that network and the camera has been greeted:
/// `letGo` ends it.
public final class Waker: @unchecked Sendable {
    public enum Step: Equatable, Sendable { case looking, comparing, asking, turningOn }

    public let stop = Stop()
    private let radio: RadioLink, log: SessionLog
    private var firewall = Radio.Firewall()
    /// Between one question and the next, and how long the person may take to compare the numbers.
    var pause: TimeInterval = 0.2, patience: TimeInterval = 90
    /// How long it goes on asking a camera that says that it cannot now.
    var insists: TimeInterval = 40
    /// Whether this camera pairs by comparing two numbers.
    private var numbers = false

    init(_ radio: RadioLink, log: SessionLog) { (self.radio, self.log) = (radio, log) }
    /// With this Mac's Bluetooth. The first time, macOS asks whether Fujilink may use it.
    public static func onThisMac(_ log: SessionLog) -> Waker { Waker(MacRadio(), log: log) }
    /// Whether the program that has this window may ask for Bluetooth: without saying what for, macOS would end it.
    public static var possible: Bool { MacRadio.mayAsk }
    /// With a camera that is not there.
    public static func simulated(_ log: SessionLog) -> Waker {
        var how = SimulatedRadio.Behaviour()
        (how.compares, how.busy) = (3, 1)
        return Waker(SimulatedRadio(how), log: log)
    }

    /// The camera has to be in its menu's PAIRING (PAIRING REGISTRATION in earlier ones), and keeps this Mac's name.
    public func pair(progress: (Step) -> Void) throws -> (Paired, CameraNetwork) {
        progress(.looking)
        let (found, kind) = try radio.find(120, stop)
        var camera = found
        if case let .key(k) = kind { camera.key = k }
        log.write("Bluetooth: a camera wants to pair, \(camera.key == nil ? "with macOS's numbers" : "with its key")")
        return (camera, try wake(camera, progress: progress))
    }

    /// One that this Mac is already paired with.
    public func wake(_ camera: Paired, progress: (Step) -> Void) throws -> CameraNetwork {
        do {
            if let k = camera.key { firewall.heard(announced: k) }
            numbers = camera.key == nil
            var drops = 0
            while true {
                do {
                    progress(.asking)
                    try radio.connect(camera, 60, stop)
                    try introduce(camera, progress)
                    return try turnOn(progress)
                } catch RadioError.dropped where drops < 2 {
                    // a recent camera hangs up as soon as the numbers are accepted, and waits for whoever it now knows
                    drops += 1
                    log.write("Bluetooth: the camera hung up; again")
                }
            }
        } catch {
            letGo()
            throw error
        }
    }

    public func letGo() {
        stop.lower()
        radio.drop()
    }

    private func write(_ o: Radio.Order) throws {
        if let why = firewall.refusal(o.word.rawValue, o.bytes) {
            log.write("REFUSED \(why)")
            throw RadioError.forbidden(why)
        }
        try radio.write(o.word.rawValue, o.bytes, stop)
    }

    private func rest(_ seconds: TimeInterval) throws {
        let until = Date() + seconds
        while until.timeIntervalSinceNow > 0 {
            if stop.isSet { throw LinkError.cancelled }
            Thread.sleep(forTimeInterval: min(0.05, max(0.001, until.timeIntervalSinceNow)))
        }
    }

    /// While macOS asks the person to compare the numbers, reading says that it is not possible yet: dropping the connection then would
    /// make the camera give up. With an earlier camera there is nothing to compare: it is only slow.
    private func patiently(_ word: Radio.Word, _ progress: (Step) -> Void) throws -> [UInt8] {
        let until = Date() + patience
        while true {
            do { return try radio.read(word, stop) } catch RadioError.comparing where until.timeIntervalSinceNow > 0 {
                if numbers { progress(.comparing) }
                try rest(pause)
            }
        }
    }

    private func introduce(_ camera: Paired, _ progress: (Step) -> Void) throws {
        if let k = camera.key {
            guard radio.has(.key) else { throw RadioError.forgotten }
            // the order in which it is known to work; the number is not kept nor written down
            if radio.has(.serial) { _ = try? radio.read(.serial, stop) }
            try write(.key(k))
        } else {
            guard radio.has(.identification) else { throw RadioError.forgotten }
            let n = try patiently(.identification, progress)
            guard n.count == 4 else { throw RadioError.refused("an identification of \(n.count) bytes") }
            firewall.heard(Radio.Word.identification.rawValue, n)
            try write(.identification(n))
        }
        try write(.name)
    }

    private func turnOn(_ progress: (Step) -> Void) throws -> CameraNetwork {
        progress(.turningOn)
        try radio.listen(.access, stop)
        func text(_ b: [UInt8]) -> String { String(decoding: b.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = text(try patiently(.network, progress))
        guard !name.isEmpty, name.count <= 32 else { throw RadioError.refused("a network without a name") }
        let password = radio.has(.password) ? text(try patiently(.password, progress)) : ""
        // what it said before being asked is not an answer
        while try radio.next(0, stop) != nil {}
        let until = Date() + insists
        while until.timeIntervalSinceNow > 0 {
            try write(.seePhotos)
            let state = try answer(until)
            if state == true {
                log.write("Bluetooth: the camera's Wi-Fi is on, \(password.isEmpty ? "without" : "with") a password")
                return CameraNetwork(name: name, password: password.isEmpty ? nil : password)
            }
            try rest(pause)
        }
        throw RadioError.busy
    }

    /// 8001, it is on; 8002, wait; 8000, not now. In a single byte, 1 and 0. Nil and false: ask again.
    private func answer(_ until: Date) throws -> Bool? {
        while until.timeIntervalSinceNow > 0 {
            guard let b = try radio.next(5, stop) else { return nil }
            switch b.count {
            case 1: return b[0] == 1
            case 2 where Wire.u16(b, 0) == 0x8001 || Wire.u16(b, 0) == 0x8003: return true
            case 2 where Wire.u16(b, 0) == 0x8002: continue
            case 2 where Wire.u16(b, 0) == 0x8000: return false
            default: throw RadioError.refused("a state that is not known: \(Wire.hex(b))")
            }
        }
        return nil
    }
}

/// A camera that is not there, over Bluetooth. It denounces what it should not hear.
final class SimulatedRadio: RadioLink, @unchecked Sendable {
    struct Behaviour {
        var kind = Radio.Kind.bond
        var network = "FUJIFILM-X100VI-1A2B", password: String? = "correcthorse"
        /// How many readings say that it cannot be yet, as while the numbers are compared, and whether it hangs up after that.
        var compares = 0, hangsUpAfterComparing = false
        /// How many times it says that it cannot now, and that it is on its way.
        var busy = 0, launching = 0
        var oldState = false, silent = 0
        var dropsAlways = false, wantsToPair = true, knowsUs = true
    }
    private var how: Behaviour, connected = false, compared = false, introduced = 0, queue: [[UInt8]] = [], listens = false, functions = 0
    private(set) var written: [(String, [UInt8])] = [], violations: [String] = [], connections = 0, drops = 0
    private let number: [UInt8] = [0x07, 0x96, 0x00, 0x00]

    init(_ how: Behaviour) { self.how = how }

    func find(_ seconds: TimeInterval, _ stop: Stop) throws -> (camera: Paired, kind: Radio.Kind) {
        guard how.wantsToPair else { throw RadioError.nobody }
        return (Paired(id: UUID(), name: "X100VI"), how.kind)
    }
    func connect(_ camera: Paired, _ seconds: TimeInterval, _ stop: Stop) throws {
        if stop.isSet { throw LinkError.cancelled }
        connections += 1
        (connected, introduced, listens, queue) = (true, 0, false, [[0, 0x80]])
        if how.dropsAlways { connected = false; throw RadioError.dropped }
    }
    private func there() throws { if !connected { throw RadioError.dropped } }
    func has(_ word: Radio.Word) -> Bool {
        switch word {
        case .key: return how.kind != .bond
        case .identification: return how.kind == .bond && how.knowsUs
        case .password: return how.password != nil
        default: return true
        }
    }
    func read(_ word: Radio.Word, _ stop: Stop) throws -> [UInt8] {
        if stop.isSet { throw LinkError.cancelled }
        try there()
        if !compared {
            if how.compares > 0 { how.compares -= 1; throw RadioError.comparing }
            compared = true
            if how.kind == .bond, how.hangsUpAfterComparing { connected = false; throw RadioError.dropped }
        }
        switch word {
        case .serial: return Array("FF230003".utf8)
        case .identification: return number
        case .network, .password:
            if introduced != 2 { violations.append("asked for \(word) without introducing itself") }
            return Array((word == .network ? how.network : how.password ?? "").utf8) + [0, 0]
        default: violations.append("read \(word)"); return []
        }
    }
    func write(_ word: String, _ b: [UInt8], _ stop: Stop) throws {
        if stop.isSet { throw LinkError.cancelled }
        try there()
        written.append((word, b))
        switch word {
        case Radio.Word.key.rawValue:
            if how.kind != .key(b) { violations.append("a key that is not its own: \(b)") }
            introduced = 1
        case Radio.Word.identification.rawValue:
            if how.kind != .bond || b != [0x07, 0x96, 0x00, 0x20] { violations.append("identification \(b)") }
            introduced = 1
        case Radio.Word.name.rawValue:
            if introduced != 1 || b != Array("Fujilink".utf8) + [0] { violations.append("name \(b), after \(introduced)") }
            introduced = 2
        case Radio.Word.function.rawValue:
            if introduced != 2 || !listens || b != [3, 0] { violations.append("function \(b), after \(introduced), listening \(listens)") }
            functions += 1
            if how.silent > 0 { how.silent -= 1; return }
            if how.busy > 0 { how.busy -= 1; queue.append(how.oldState ? [0] : [0, 0x80]); return }
            queue += Array(repeating: [2, 0x80], count: how.launching) + [how.oldState ? [1] : [1, 0x80]]
        default: violations.append("wrote \(word) = \(b)")
        }
    }
    func listen(_ word: Radio.Word, _ stop: Stop) throws { try there(); if word != .access { violations.append("listens to \(word)") }; listens = true }
    func next(_ seconds: TimeInterval, _ stop: Stop) throws -> [UInt8]? {
        if stop.isSet { throw LinkError.cancelled }
        try there()
        return queue.isEmpty ? nil : queue.removeFirst()
    }
    func drop() { drops += 1; connected = false }
}
