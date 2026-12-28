import AppKit
import FujilinkKit
import FujilinkUI
import SwiftUI

@main
struct FujilinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("Fujilink") { LinkView(model: delegate.model).tint(Self.cedar) }
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(replacing: .appInfo) { Button("\(Tx.t("about")) Fujilink") { Self.about() } }
            }
    }

    /// CedarLabs' cedar (#92552F), the accent of the CedarLabs apps.
    static let cedar = Color(.sRGB, red: 0x92 / 255, green: 0x55 / 255, blue: 0x2F / 255)

    @MainActor static func about() {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let text = NSAttributedString(string: "\(Tx.t("about.by"))\n\n\(Tx.t("readOnly"))\n\n\(Tx.t("about.what"))",
                                      attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: centred])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = LinkModel()
    private var simulated: SimulatedCamera?
    private var test: String?, card: String?

    override init() {
        super.init()
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--self-test"), i + 1 < a.count { test = a[i + 1] }
        if let i = a.firstIndex(of: "--card"), i + 1 < a.count { card = a[i + 1] }
        if a.contains("--simulate") {
            var how = SimulatedCamera.Behaviour()
            (how.waitsForOK, how.pause) = (8, 0.02)
            simulated = SimulatedCamera(files: SampleCard.files(), behaviour: how)
            model.simulated = true
            model.settings.host = "127.0.0.1"
            model.settings.port = simulated?.port ?? 0
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        // a bare executable (swift run) is not a foreground app until it says so
        NSApp.setActivationPolicy(.regular)
        if test == nil { NSApp.activate(ignoringOtherApps: true) }
        if let test { Task { exit(await SelfTest.run(model, report: URL(fileURLWithPath: test), card: card) ? 0 : 1) } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// The camera is told goodbye, also when the app is closed in the middle of a photo.
    func applicationWillTerminate(_ n: Notification) { model.closeNow() }
}
