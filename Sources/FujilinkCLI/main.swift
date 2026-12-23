// fujilink-cli: the same as the window, from a terminal. The camera has to be waiting (playback menu, WIRELESS
// COMMUNICATION) and the Mac on its Wi-Fi. `--simulate` uses a camera that is not there.
import Foundation
import FujilinkKit

func usage() -> Never {
    print("""
    usage: fujilink-cli look                      introduces itself, reads what the camera says of itself, and leaves
           fujilink-cli list                      what is on the card
           fujilink-cli copy FOLDER [NAME ...]    copies what is not in FOLDER yet, or only those names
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
    simulated = SimulatedCamera(files: SampleCard.files())
    settings.host = "127.0.0.1"
    settings.port = simulated!.port
}
if let i = args.firstIndex(of: "--gallery") {
    guard i + 1 < args.count, let g = UInt16(args[i + 1]).flatMap(Order.Gallery.init) else { usage() }
    settings.gallery = g
    args.removeSubrange(i...i + 1)
}
guard let what = args.first, ["look", "list", "copy"].contains(what), what != "copy" || args.count > 1 else { usage() }

let log = SessionLog(folder: SessionLog.defaultFolder)
let session = CameraSession(settings: settings, log: log)
// ⌃C: finishes the piece under way and says goodbye, instead of leaving the camera halfway
signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupt.setEventHandler { session.stop.raise() }
interrupt.resume()

func tell(_ s: CameraSession.Step) {
    let words: [CameraSession.Step: String] = [.connecting: "looking for the camera…", .waitingForOK: "press OK on the camera", .openingGallery: "opening the gallery…"]
    if let w = words[s] { FileHandle.standardError.write(Data((w + "\n").utf8)) }
}

var failed = 0
do {
    if what == "look" {
        for (n, v) in try session.lookOnly(progress: tell) {
            print(n.padding(toLength: 32, withPad: " ", startingAt: 0),
                  n == "camera" ? String(decoding: v ?? [], as: UTF8.self) : v.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") } ?? "the camera does not have it")
        }
    } else {
        try session.open(progress: tell)
        print("\(session.cameraName): \(session.handles.count) files")
        let copier = what == "copy" ? Copier(folder: URL(fileURLWithPath: args[1])) : nil
        for h in session.handles {
            // the camera takes long to give lengths: not for the ones that are only passed by
            if args.count > 2, !args.dropFirst(2).contains(try session.info(h, realSize: false).name) { continue }
            let item = try session.info(h)
            let line = "\(item.name)  \(item.size ?? 0) bytes  \(item.pixels.width)×\(item.pixels.height)"
            guard let copier else { print(line); continue }
            do {
                switch try copier.copy(item, from: session) {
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
        session.close()
    }
} catch {
    session.close()
    print("\(error)")
    failed += 1
}
print("log: \(log.url?.path ?? "-")")
exit(failed == 0 ? 0 : 1)
