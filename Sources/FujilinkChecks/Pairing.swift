// Asking a recent camera, over Bluetooth, to turn its Wi-Fi on: what can be written, in what order, and what happens when the camera
// says that it cannot, hangs up or does not know this Mac. With a camera that is not there.
import Foundation
@testable import FujilinkKit
import FujilinkUI

func pairingCore() {
    typealias W = Radio.Word
    let key: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF], number: [UInt8] = [0x07, 0x96, 0x00, 0x00], name = Array("Fujilink".utf8) + [0]

    // of all that a camera has to write on, four words, and in each of them one value
    var wall = Radio.Firewall()
    check(wall.refusal(W.key.rawValue, key) != nil && wall.refusal(W.identification.rawValue, [7, 0x96, 0, 0x20]) != nil, "something nobody has said can be written")
    wall.heard(announced: key)
    wall.heard(W.identification.rawValue, number)
    let good: [(W, [UInt8])] = [(.key, key), (.name, name), (.identification, [7, 0x96, 0, 0x20]), (.function, [3, 0])]
    for (w, b) in good {
        check(wall.refusal(w.rawValue, b) == nil, "\(w) cannot be written")
        for i in b.indices { for bit in 0..<8 { var c = b; c[i] ^= 1 << bit; check(wall.refusal(w.rawValue, c) != nil, "\(w) = \(c)") } }
        check(wall.refusal(w.rawValue, b + [0]) != nil && wall.refusal(w.rawValue, Array(b.dropLast())) != nil && wall.refusal(w.rawValue, []) != nil, "\(w), of another length")
        for other in W.allCases where other != w { check(wall.refusal(other.rawValue, b) != nil, "\(other) = \(b)") }
    }
    // settings, clock, location, shutter, files and firmware, as other programs have them, and what identifies the maker's own app
    for u in ["f14e7a88-6f57-4872-a69b-b47ef3295c9b", "f1897eb9-a9aa-40f0-8ce6-2fa7915bc459", "7fcf49c6-4ff0-4777-a03d-1a79166af7a8", "7f3400fe-17e7-4b80-8a0e-81b0343c1b49",
              "051dd980-df9d-4472-a2e1-35811dd24ee1", "c922ac69-9480-4348-8f4b-9ee29bc30d1d", "ac0c799a-fa6c-4df5-bbc5-bb95cce7e6ea", "68052e8a-fb91-404f-8847-0eb4be24308c",
              "b9bfd37f-ccad-4d36-a1ee-018e792b3edf", "0f36ec14-29e5-411a-a1b6-64ee8383f090", W.network.rawValue, W.password.rawValue, W.access.rawValue, "2A25"] {
        for b in good.map(\.1) + [[1, 0], [0, 0], [4, 0]] { check(wall.refusal(u, b) != nil && wall.refusal(u.uppercased(), b) != nil, "\(u) = \(b)") }
    }

    // who it is
    let shows: [([UInt8], Radio.Kind?)] = [([0xD8, 4, 2] + key, .key(key)), ([0xD8, 4, 2] + key + [1], .key(key)),
                                           ([0xD8, 4, 1] + Array("1A2B3".utf8), .bond), ([0xD8, 4, 1], .bond),
                                           ([0xD8, 4, 2, 1, 2, 3], nil), ([0xD8, 4], nil), ([], nil), ([0x4C, 0, 2, 1, 2, 3, 4], nil), ([0xD8, 5, 2, 1, 2, 3, 4], nil), ([0xD7, 4, 1, 1, 2, 3, 4], nil), ([0xD8, 4, 3, 1, 2, 3, 4], nil)]
    for (b, k) in shows { check(Radio.kind(b) == k, "\(b) shows \(String(describing: Radio.kind(b)))") }
    for (s, m) in [("1A2BX100VI-1A2B", "X100VI"), ("9F00X-T50-9F00", "X-T50"), ("X100VI", "X100VI"), ("X-T50", "X-T50"), ("", ""), ("-", "-"), ("ABAB-AB", "AB")] {
        check(Radio.model(s) == m, "\(s) is called \(Radio.model(s))")
    }

    // the whole of it, with either kind of camera, in each of its moods
    // with little power, a wait of a millisecond can take three hundred: only what has to run out of patience has little of it
    func waker(_ how: SimulatedRadio.Behaviour) -> (Waker, SimulatedRadio) {
        let r = SimulatedRadio(how), w = Waker(r, log: SessionLog(folder: nil))
        (w.pause, w.patience, w.insists) = (0.001, how.compares > 1000 ? 0.2 : 60, how.busy > 1000 ? 0.2 : 60)
        return (w, r)
    }
    for kind in [Radio.Kind.bond, .key(key)] {
        for mood in 0..<7 {
            var how = SimulatedRadio.Behaviour()
            how.kind = kind
            if kind != .bond { how.password = nil; how.network = "FUJIFILM-X-T30 II-1A2B" }
            switch mood {
            case 1: how.compares = 5
            case 2: (how.compares, how.hangsUpAfterComparing) = (3, true)
            case 3: how.busy = 3
            case 4: how.launching = 4
            case 5: (how.oldState, how.busy) = (true, 2)
            case 6: how.silent = 2
            default: break
            }
            let (w, r) = waker(how)
            var steps: [Waker.Step] = []
            do {
                let (camera, network) = try w.pair { if steps.last != $0 { steps.append($0) } }
                check(network == CameraNetwork(name: how.network, password: how.password), "\(kind), \(mood): \(network)")
                check(camera.key == (kind == .bond ? nil : key) && camera.name == "X100VI", "\(kind), \(mood): \(camera)")
                let again = kind == .bond && mood == 2 ? 2 : 1, functions = mood == 3 ? 4 : mood == 5 || mood == 6 ? 3 : 1
                let first: (String, [UInt8]) = kind == .bond ? (W.identification.rawValue, [7, 0x96, 0, 0x20]) : (W.key.rawValue, key)
                let want = [first, (W.name.rawValue, name)] + Array(repeating: (W.function.rawValue, [3, 0]), count: functions)
                check(r.connections == again && r.written.map(\.0) == want.map(\.0) && r.written.map(\.1) == want.map(\.1), "\(kind), \(mood): \(r.connections) times, wrote \(r.written)")
                check(r.violations.isEmpty && r.drops == 0, "\(kind), \(mood): \(r.violations), \(r.drops)")
                check(steps.first == .looking && steps.last == .turningOn && steps.contains(.comparing) == (kind == .bond && [1, 2].contains(mood)), "\(kind), \(mood): \(steps)")
                w.letGo()
                check(r.drops == 1, "it does not let go")
                // another day, without looking for it nor pairing again
                let (w2, r2) = waker(how)
                check(try w2.wake(camera, progress: { _ in }) == network && r2.violations.isEmpty, "\(kind), \(mood): another day, \(r2.violations)")
            } catch { check(false, "\(kind), \(mood): \(error), \(r.written), \(r.violations)") }
        }
    }

    // when it does not go well: it says what, writes nothing more and lets the camera go
    func fails(_ what: String, _ how: SimulatedRadio.Behaviour, _ e: RadioError, stops: Bool = false) {
        let (w, r) = waker(how)
        if stops { w.stop.raise() }
        do { _ = try w.pair { _ in }; check(false, "\(what): it goes on") } catch {
            check(stops ? (error as? LinkError) == .cancelled : (error as? RadioError) == e, "\(what): \(error)")
            check(r.violations.isEmpty && (r.drops == 1 || r.connections == 0), "\(what): \(r.violations), \(r.drops)")
        }
    }
    var how = SimulatedRadio.Behaviour()
    how.wantsToPair = false; fails("nobody", how, .nobody)
    how = .init(); how.dropsAlways = true; fails("it hangs up every time", how, .dropped)
    how = .init(); how.knowsUs = false; fails("it does not know us", how, .forgotten)
    how = .init(); how.compares = 1_000_000; fails("nobody compares the numbers", how, .comparing)
    how = .init(); how.busy = 1_000_000; fails("it never can", how, .busy)
    how = .init(); how.network = ""; fails("no network", how, .refused("a network without a name"))
    how = .init(); how.network = String(repeating: "x", count: 40); fails("a name too long", how, .refused("a network without a name"))
    fails("stopped", .init(), .nobody, stops: true)
    // it is not tried for ever
    how = .init(); how.dropsAlways = true
    let (tired, r) = waker(how)
    _ = try? tired.pair { _ in }
    check(r.connections == 3, "it hangs up every time, and it is called \(r.connections) times")
    // what is not on the list does not go out, wherever it comes from: here, from what was kept of a camera
    how = .init(); how.kind = .key(key)
    let (odd, silent) = waker(how)
    do { _ = try odd.wake(Paired(id: UUID(), name: "X-T50", key: [1, 2, 3]), progress: { _ in }); check(false, "a key of three bytes goes out") } catch {
        if case RadioError.forbidden = error {} else { check(false, "a key of three bytes: \(error)") }
        check(silent.written.isEmpty && silent.drops == 1, "a key of three bytes: \(silent.written)")
    }
}

@MainActor
func pairing() async {
    let cam = SimulatedCamera(files: SampleCard.files(6))!, m = LinkModel()
    (m.keepsSettings, m.logFolder, m.folder) = (false, nil, tmp.appendingPathComponent(UUID().uuidString))
    (m.settings.host, m.settings.port, m.settings.settle, m.settings.pollEvery) = ("127.0.0.1", cam.port, 0, 0.01)
    var how = SimulatedRadio.Behaviour(), radios: [SimulatedRadio] = []
    how.compares = 2
    m.openRadio = { log in
        let r = SimulatedRadio(how), w = Waker(r, log: log)
        radios.append(r)
        w.pause = 0.001
        return w
    }
    let known = m.paired
    check(m.radio == .quiet && radios.isEmpty, "the radio is used before anyone asks")
    await m.pair()
    check(m.radio == .on(CameraNetwork(name: "FUJIFILM-X100VI-1A2B", password: "correcthorse")) && m.phase == .idle && m.problem == nil, "paired: \(m.radio), \(m.problem ?? "")")
    check(m.paired.count == known.count + 1 && m.paired.last?.name == "X100VI", "the cameras it knows: \(m.paired)")
    // the connection goes on until the camera has been greeted over its Wi-Fi
    check(radios.count == 1 && radios[0].drops == 0, "it lets go too early")
    await m.connect()
    check(m.phase == .ready && radios[0].drops == 1 && m.radio == .quiet, "greeted: \(m.phase), \(radios[0].drops), \(m.radio)")
    await m.disconnect()
    // the next day
    await m.wake(m.paired.last!)
    check(m.radio == .on(CameraNetwork(name: "FUJIFILM-X100VI-1A2B", password: "correcthorse")) && radios.count == 2, "another day: \(m.radio)")
    m.stopRadio()
    check(m.radio == .quiet && radios[1].drops == 1, "let go by hand: \(m.radio), \(radios[1].drops)")
    // and when it goes wrong
    how.knowsUs = false
    await m.wake(m.paired.last!)
    check(m.radio == .quiet && m.problem == Tx.t("e.forgotten") && radios.last?.drops == 1, "it does not know us: \(m.problem ?? "")")
    let last = m.paired.last!
    m.forget(last)
    check(m.paired == known, "it is not forgotten")
    cam.shutDown()
}
