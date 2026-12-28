// A camera in PC AUTO SAVE: it looks for this Mac, is answered with three texts and no others, and gives its files, RAF included.
import Darwin
import Foundation
@testable import FujilinkKit
import FujilinkUI

/// Three ports that nobody is using now.
func freePorts() -> Doorbell.Ports {
    func one(_ kind: Int32) -> UInt16 {
        let fd = socket(AF_INET, kind, 0)
        defer { close(fd) }
        var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(fd, $0, n); getsockname(fd, $0, &n) } }
        return UInt16(bigEndian: a.sin_port)
    }
    return .init(camera: one(SOCK_STREAM), connect: one(SOCK_STREAM), register: one(SOCK_STREAM))
}

func sendingCore() {
    // what can be said: the three texts, and none of what is one byte away from them
    let good = [Doorbell.registered, Doorbell.welcome, Doorbell.here("192.168.1.32", 51540)]
    for g in good {
        let b = Array(g.utf8)
        check(Doorbell.mayBeSaid(b), "it cannot be said: \(g)")
        for i in b.indices {
            var c = b
            c[i] = c[i] == 0x41 ? 0x42 : 0x41
            check(!Doorbell.mayBeSaid(c), "it can be said: \(String(decoding: c, as: UTF8.self))")
            c.remove(at: i)
            check(!Doorbell.mayBeSaid(c) || g.hasPrefix("NOTIFY") && (0x30...0x39).contains(b[i]), "it can be said: \(String(decoding: c, as: UTF8.self))")
        }
        check(!Doorbell.mayBeSaid(b + [10]) && !Doorbell.mayBeSaid(b + b) && !Doorbell.mayBeSaid([]), "it can be said with more behind")
    }

    // who calls: only what has a camera's shape, and gives its own address
    func shout(_ what: String, _ address: String = "10.0.0.9", _ service: String = "PCAUTOSAVE/1.0") -> [UInt8] {
        Array("DISCOVER \(what) HTTP/1.1\r\nMX:3\r\nHOST:10.0.0.255:51541\r\nDSCADDR:\(address)\r\nSERVICE:\(service)\r\n".utf8)
    }
    check(Doorbell.ring(shout("*"), from: "10.0.0.9") == .register && Doorbell.ring(shout("Fujilink"), from: "10.0.0.9") == .connect("Fujilink"), "a camera's call is not understood")
    for (b, from) in [(shout("*"), "10.0.0.8"), (shout("*", "8.8.8.8"), "10.0.0.9"), (shout("*", "10.0.0.9", "TETHER/1.0"), "10.0.0.9"), (shout("a b"), "10.0.0.9"), (shout(""), "10.0.0.9"),
                      ([], "10.0.0.9"), (Array("M-SEARCH * HTTP/1.1\r\nDSCADDR:10.0.0.9\r\nSERVICE:PCAUTOSAVE/1.0\r\n".utf8), "10.0.0.9"), (shout("*") + [UInt8](repeating: 65, count: 2000), "10.0.0.9"),
                      (shout("*") + [0xFF], "10.0.0.9")] {
        check(Doorbell.ring(b, from: from) == nil, "taken for a camera: \(String(decoding: b.prefix(90), as: UTF8.self)) from \(from)")
    }
    var dice = Rng(s: 51542)
    for _ in 0..<20_000 {
        var b = shout(["*", "Fujilink", "desktop"][dice.int(0...2)])
        for _ in 0...dice.int(0...4) { b[dice.int(0...(b.count - 1))] = UInt8(truncatingIfNeeded: dice.next()) }
        b = Array(b.prefix(dice.int(0...b.count)))
        if let r = Doorbell.ring(b, from: "10.0.0.9") { check(String(decoding: b, as: UTF8.self).contains("DSCADDR:10.0.0.9") || String(decoding: b, as: UTF8.self).contains("DSCADDR: 10.0.0.9"), "\(r) from \(b)") }
    }

    // what a camera may hear when it is in that state, and one that is not
    func setting(_ p: UInt32, _ v: [UInt8]) -> [UInt8] {
        Wire.container(.command, code: 0x1016, transaction: 7, content: Wire.bytes(p)) + Wire.container(.data, code: 0x1016, transaction: 7, content: v)
    }
    func news(_ state: UInt32) -> [UInt8] { Wire.join(Wire.bytes(UInt16(2)), Wire.bytes(UInt16(0xD222)), Wire.bytes(UInt32(3)), Wire.bytes(UInt16(0xDF00)), Wire.bytes(state)) }
    var wall = Firewall()
    let one = Wire.bytes(UInt32(1))
    wall.heard(0xDF23, one)
    for m in UInt16.min...UInt16.max { if [2, 11, 20].contains(m) != (wall.refusal(setting(0xDF01, Wire.bytes(m))) == nil) { check(false, "mode \(m) outside PC AUTO SAVE") } }
    check(wall.refusal(setting(0xDF23, one)) != nil, "a version for PC AUTO SAVE outside it")
    wall.heard(0xD212, news(3))
    for m in UInt16.min...UInt16.max { if [3, 5].contains(m) != (wall.refusal(setting(0xDF01, Wire.bytes(m))) == nil) { check(false, "mode \(m) in PC AUTO SAVE") } }
    check(wall.refusal(setting(0xDF23, one)) == nil && wall.refusal(setting(0xDF23, Wire.bytes(UInt32(2)))) != nil, "the version for PC AUTO SAVE")
    wall.heard(0xD212, news(6))
    check(wall.refusal(setting(0xDF01, [3, 0])) != nil && wall.refusal(setting(0xDF01, [20, 0])) == nil, "back from PC AUTO SAVE")
    wall.heard(0xD212, Array(news(3).prefix(11)))
    check(wall.refusal(setting(0xDF01, [3, 0])) != nil, "half the news is news")
}

@MainActor
func sending() async {
    let sample = SampleCard.files(12)
    func until(_ seconds: Double, _ what: () -> Bool) async -> Bool {
        let end = Date() + seconds
        while !what() { if end.timeIntervalSinceNow < 0 { return false }; try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }
    func contents(_ u: URL) -> [String: Data] {
        let l = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []
        return Dictionary(uniqueKeysWithValues: l.map { ($0.lastPathComponent, (try? Data(contentsOf: $0)) ?? Data()) })
    }
    let whole = Dictionary(uniqueKeysWithValues: sample.values.map { ($0.name, Data($0.data)) })
    func open(_ how: SimulatedCamera.Behaviour, _ sample: [UInt32: SimulatedCamera.File]) -> (SimulatedCamera, LinkModel, Doorbell.Ports) {
        var how = how
        how.state = 3
        let cam = SimulatedCamera(files: sample, behaviour: how)!, m = LinkModel(), ports = freePorts()
        (m.keepsSettings, m.logFolder, m.folder) = (false, nil, tmp.appendingPathComponent(UUID().uuidString))
        (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("10.255.255.1", cam.port, 0, 0.01)
        (m.settings.answerTimeout, m.settings.pieceTimeout, m.settings.connectTimeout, m.settings.callTimeout) = (0.5, 0.5, 0.5, 20)
        m.settings.doorbell = ports
        (m.onNetwork, m.patience, m.firstWait, m.wordEvery) = ({ false }, 20, 0.05, 0.05)
        return (cam, m, ports)
    }
    func call(_ c: SimulatedCamera.Call, register: Bool = false) async -> (notified: String?, answered: String?) {
        await withCheckedContinuation { k in Thread.detachNewThread { k.resume(returning: SimulatedCamera.call(c, register: register)) } }
    }

    // the first time it registers this Mac; then it calls, and everything comes, RAF and films too
    for modes in [[3], [5], [3, 5]] as [Set<UInt16>] {
        var how = SimulatedCamera.Behaviour()
        (how.autoSaveModes, how.refusesHandles) = (modes, true)
        // some cameras number their files from the newest, others from the oldest
        let backwards = modes == [5]
        let (cam, m, ports) = open(how, backwards ? Dictionary(uniqueKeysWithValues: sample.map { (13 - $0, $1) }) : sample), c = SimulatedCamera.Call(ports: ports)
        let opening = Task { await m.connect(.autoSave) }
        let waits = await until(5) { m.phase == .opening(.waitingToBeCalled) }
        try? await Task.sleep(for: .milliseconds(50))
        let first = await call(c, register: true), known = await until(5) { m.phase == .opening(.registered) }
        check(waits && known && first.notified == "NOTIFY * HTTP/1.1\r\nHOST: 127.0.0.1:\(ports.camera)\r\nIMPORTER: Fujilink\r\n" && first.answered == Doorbell.registered, "registering: \(waits), \(known), \(first)")
        check(cam.visits == 0, "it talks to a camera that has only registered")
        let second = await call(c)
        check(second.notified == first.notified && second.answered == Doorbell.welcome, "calling: \(second)")
        await opening.value
        let listed = await until(10) { m.listed }
        check(listed && m.rows.count == 12 && m.count(.raw) == sample.values.filter { $0.name.hasSuffix("RAF") }.count && m.kept == 0 && m.rows.allSatisfy { $0.thumbnail == nil }, "what a camera that called has: \(m.phase), \(m.told), \(m.problem ?? "")")
        check(m.rows.map(\.id) == (backwards ? (1...12).reversed() : Array(1...12)), "the newest first: \(m.rows.map(\.id))")
        await m.copy(m.newOnes)
        check(contents(m.folder) == whole && m.phase == .ready && m.newOnes.isEmpty && m.problem == nil, "what a camera sent: \(contents(m.folder).keys.sorted()), \(m.problem ?? "")")
        await m.disconnect()
        cam.waitForSilence()
        check(cam.violations.isEmpty && cam.politeEnds == 1, "in PC AUTO SAVE: \(cam.violations), \(cam.politeEnds)")
        // two of them are not the same: 5 is only for one that does not take 3
        // the version is agreed once, as the camera gives it, and before asking for any file
        let agreed = cam.orders.indices.filter { cam.orders[$0].code == 0x1016 && cam.orders[$0].parameters == [0xDF23] }, firstFile = cam.orders.firstIndex { $0.code == 0x1008 }
        check(agreed.count == 1 && cam.orders[agreed[0]].value == Wire.bytes(UInt32(1)) && agreed[0] < firstFile ?? 0, "the version: \(agreed), \(String(describing: firstFile))")
        let said = cam.orders.filter { $0.code == 0x1016 && $0.parameters == [0xDF01] }.map { Wire.u16($0.value, 0) }
        check(said == (modes.contains(3) ? [3] : [3, 5]), "the modes: \(said)")
        cam.shutDown()
    }

    // those that are not answered, or do not go on: the wait does
    do {
        let (cam, m, ports) = open(.init(), sample), good = SimulatedCamera.Call(ports: ports)
        let opening = Task { await m.connect(.autoSave) }
        _ = await until(5) { m.phase == .opening(.waitingToBeCalled) }
        try? await Task.sleep(for: .milliseconds(50))
        var other = good, liar = good, tether = good, rude = good
        (other.first, liar.saysItIs, tether.service, rude.asksFor) = ("desktop", "192.168.1.77", "TETHER/1.0", "DELETE /guest HTTP/1.1")
        for (name, c) in [("another computer's", other), ("one that gives another address", liar), ("another service", tether)] {
            let r = await call(c)
            check(r.notified == nil && r.answered == nil, "\(name) is answered: \(r)")
        }
        let r = await call(rude)
        check(r.notified != nil && r.answered == nil, "what is asked for at the door is not looked at: \(r)")
        check(m.phase == .opening(.waitingToBeCalled) && cam.visits == 0, "after those: \(m.phase), \(cam.visits)")
        let last = await call(good)
        await opening.value
        check(last.answered == Doorbell.welcome && m.phase == .ready, "and after them, a good one: \(last), \(m.phase), \(m.problem ?? "")")

        // while one has the doors, another cannot
        let second = LinkModel()
        (second.keepsSettings, second.logFolder, second.settings) = (false, nil, m.settings)
        second.settings.callTimeout = 0.3
        await second.connect(.autoSave)
        check(second.phase == .idle && second.problem == Tx.t("e.nobodyCalled"), "the doors are left open after the call: \(second.problem ?? "")")
        await m.disconnect()
        cam.shutDown()
    }
    do {
        let (cam, m, ports) = open(.init(), sample)
        let bell = try Doorbell(ports: ports, log: SessionLog(folder: nil), stop: Stop())
        await m.connect(.autoSave)
        check(m.phase == .idle && m.problem == Tx.t("e.occupied"), "another program has the doors: \(m.problem ?? "")")
        bell.close()
        // stopped while it waits
        let opening = Task { await m.connect(.autoSave) }
        _ = await until(5) { m.phase == .opening(.waitingToBeCalled) }
        let from = Date()
        m.stop()
        await opening.value
        check(m.phase == .idle && m.problem == Tx.t("e.cancelled") && -from.timeIntervalSinceNow < 1, "stopping a wait: \(m.phase), \(m.problem ?? ""), \(-from.timeIntervalSinceNow) s")
        cam.shutDown()
    } catch { check(false, "the doors: \(error)") }

    // it leaves in the middle: it is waited for, has to call again, and the file goes on from where it was
    do {
        var how = SimulatedCamera.Behaviour()
        (how.hangsUpAfterPieces, how.hangsUpVisits) = (4, 1)
        let (cam, m, ports) = open(how, sample), c = SimulatedCamera.Call(ports: ports)
        let opening = Task { await m.connect(.autoSave) }
        _ = await until(5) { m.phase == .opening(.waitingToBeCalled) }
        try? await Task.sleep(for: .milliseconds(50))
        _ = await call(c)
        await opening.value
        _ = await until(10) { m.listed }
        let copying = Task { await m.copy(m.newOnes) }
        let away = await until(10) { m.phase == .returning(.waitingToBeCalled) }
        try? await Task.sleep(for: .milliseconds(50))
        let again = await call(c)
        await copying.value
        check(away && again.answered == Doorbell.welcome && contents(m.folder) == whole && m.phase == .ready && m.returns == 1, "called again: \(away), \(again), \(m.phase), \(contents(m.folder).keys.sorted()), \(m.problem ?? "")")
        let asked = cam.orders.filter { $0.code == 0x101B }.reduce(0) { $0 + Int($1.parameters[2]) }
        check(asked <= sample.values.reduce(0) { $0 + $1.data.count } + 512 + Int(Order.window), "called again: \(asked) bytes asked for")
        await m.disconnect()
        cam.waitForSilence()
        check(cam.violations.isEmpty, "called again: \(cam.violations)")
        cam.shutDown()
    }
}
