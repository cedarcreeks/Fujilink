// fujilink-cli: the same as the window, from a terminal. The camera has to be waiting (playback menu, WIRELESS
// COMMUNICATION) and the Mac on its Wi-Fi; or the camera connected by cable as a card reader, or its card in the Mac.
// `--simulate` uses a camera that is not there.
import Foundation
import FujilinkKit

func usage() -> Never {
    print("""
    usage: fujilink-cli look                      introduces itself, reads what the camera says of itself, and leaves
           fujilink-cli list                      what is on the card
           fujilink-cli copy FOLDER [NAME ...]    copies what is not in FOLDER yet, or only those names
           fujilink-cli kinds FOLDER              which kinds of file the camera gives, opening the card in this way (see
                                                  --gallery), and the first RAF, if there is one, copied to FOLDER
           fujilink-cli cards                     the cards and Fujifilm cameras connected to the Mac
      --card NAME     that card, or camera on its cable, instead of the Wi-Fi: for list and copy
      --auto-save     waits for a camera to send its photos (its function PC AUTO SAVE), RAF included: for list and copy. Both on
                      the same Wi-Fi network; the first time, the camera has to register this Mac, which is called Fujilink
      --simulate      a simulated camera instead of a real one
      --gallery N     20, 11 or 2: which way of opening the gallery, instead of the one the camera's versions say
    Every session leaves its log in \(SessionLog.defaultFolder.path)
    """)
    exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
var settings = CameraSession.Settings()
var simulated: SimulatedCamera?
if let i = args.firstIndex(of: "--simulate") {
    args.remove(at: i)
    var how = SimulatedCamera.Behaviour()
    if args.contains("--auto-save") { how.state = 3 }
    simulated = SimulatedCamera(files: SampleCard.files(), behaviour: how)
    settings.host = "127.0.0.1"
    settings.port = simulated!.port
}
if let i = args.firstIndex(of: "--gallery") {
    guard i + 1 < args.count, let g = UInt16(args[i + 1]).flatMap(Order.Gallery.init) else { usage() }
    settings.gallery = g
    args.removeSubrange(i...i + 1)
}
var card: String?
if let i = args.firstIndex(of: "--card") {
    guard i + 1 < args.count else { usage() }
    card = args[i + 1]
    args.removeSubrange(i...i + 1)
}
var sends = false
if let i = args.firstIndex(of: "--auto-save") { sends = true; args.remove(at: i) }
if sends { simulated?.callsThisMac(settings) }
guard let what = args.first, !sends || card == nil && ["list", "copy"].contains(what), ["look", "list", "copy", "kinds", "cards"].contains(what), card == nil || ["list", "copy"].contains(what), !["copy", "kinds"].contains(what) || args.count > 1 else { usage() }

let log = SessionLog(folder: SessionLog.defaultFolder)
let session = CameraSession(settings: settings, log: log)
var source: any PhotoSource = sends ? AutoSaveSession(settings: settings, log: log) : session
if what == "cards" || card != nil {
    // macOS tells of them one by one, and never says that there are no more
    let devices = ConnectedDevices(), until = Date() + 5
    devices.start()
    while until.timeIntervalSinceNow > 0, card == nil || !devices.list.contains(where: { $0.name == card }) { RunLoop.main.run(mode: .default, before: Date() + 0.05) }
    if what == "cards" {
        devices.list.forEach { print($0.name) }
        exit(devices.list.isEmpty ? 1 : 0)
    }
    guard let c = devices.list.first(where: { $0.name == card }), let s = devices.session(c.id, log: log) else { print("there is no \(card!) connected"); exit(1) }
    source = s
}
// ⌃C: finishes the piece under way and says goodbye, instead of leaving the camera halfway
signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupt.setEventHandler { source.stop.raise() }
interrupt.resume()

func tell(_ s: CameraSession.Step) {
    let words: [CameraSession.Step: String] = [.waitingToBeCalled: "waiting for the camera to call: ▶, MENU/OK, PC AUTO SAVE", .registered: "the camera knows this Mac now: ▶, MENU/OK, PC AUTO SAVE",
                                               .connecting: "looking for the camera…", .waitingForOK: "press OK on the camera", .openingGallery: "opening the gallery…"]
    if let w = words[s] { FileHandle.standardError.write(Data((w + "\n").utf8)) }
}

var failed = 0
do {
    if what == "look" {
        for (n, v) in try session.lookOnly(progress: tell) {
            print(n.padding(toLength: 32, withPad: " ", startingAt: 0),
                  n == "camera" ? String(decoding: v ?? [], as: UTF8.self) : v.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") } ?? "the camera does not have it")
        }
    } else if what == "kinds" {
        try session.open(progress: tell)
        let o = try session.offer()
        print("\(session.cameraName), gallery \(session.gallery?.rawValue ?? 0): lists \(o.listed), plain list \(o.plainList.map(String.init) ?? "no"), on the card \(o.onTheCard)")
        for s in o.seen { print("  \(s.handle)  \(s.what)") }
        if let raw = o.raw {
            print("its miniature: \(try session.glance(raw.handle).thumbnail.map { "\($0.count) bytes" } ?? "none")")
            let item = try session.info(raw.handle), t0 = Date()
            print("RAF: \(item.name), \(item.size ?? 0) bytes")
            print("  \(try Copier(folder: URL(fileURLWithPath: args[1])).copy(item, from: session)) in \(String(format: "%.1f", -t0.timeIntervalSinceNow)) s")
        } else { print("no RAF among them") }
        session.close()
    } else {
        try source.open(progress: tell)
        print("\(source.cameraName): \(source.handles.count) files")
        let copier = what == "copy" ? Copier(folder: URL(fileURLWithPath: args[1])) : nil
        for h in source.handles {
            // the camera takes long to give lengths: not for the ones that are only passed by
            if args.count > 2, !args.dropFirst(2).contains(try source.info(h, realSize: false).name) { continue }
            let item = try source.info(h, realSize: true)
            let line = "\(item.name)  \(item.size ?? 0) bytes  \(item.pixels.width)×\(item.pixels.height)"
            guard let copier else { print(line); continue }
            do {
                switch try copier.copy(item, from: source) {
                case let .copied(u, reduced): print("\(line)  → \(u.path)\(reduced ? "  SMALLER than on the camera (its RESIZE IMAGE FOR SMARTPHONE is on)" : "")")
                case .alreadyThere: print("\(line)  already there")
                }
            } catch let e as CopyError {
                print("\(item.name): \(e)")
                failed += 1
                if case .damaged = e { continue }
                break
            }
        }
        source.close()
    }
} catch {
    source.close()
    print("\(error)")
    failed += 1
}
print("log: \(log.url?.path ?? "-")")
exit(failed == 0 ? 0 : 1)
