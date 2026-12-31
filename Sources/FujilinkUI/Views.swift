import AppKit
import FujilinkKit
import SwiftUI
import UniformTypeIdentifiers

/// The whole window: how to connect, and once connected, what is on the card.
public struct LinkView: View {
    @ObservedObject var model: LinkModel
    /// Read here so that choosing another language redraws the whole window in it.
    @AppStorage(Tx.languageKey) private var language = Language.en.rawValue

    public init(model: LinkModel) { self.model = model }

    private var connected: Bool { if case .returning = model.phase { return true } else { return [.ready, .copying].contains(model.phase) } }

    public var body: some View {
        VStack(spacing: 0) {
            if connected || !model.rows.isEmpty { Gallery(model: model) } else { Guide(model: model) }
            Divider()
            BottomBar(model: model)
        }
        .id(language)
        .frame(minWidth: 760, minHeight: 520)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in model.lookAtNetwork() }
        .onAppear { model.lookAtNetwork(); model.lookForCards() }
    }
}

/// The three steps, in order, with what the Mac can tell by itself.
struct Guide: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        ScrollViewReader { page in
            whole
                // what has just been opened, or has just happened, may be under the edge of the window
                .onChange(of: model.explainsPairing) { if $0 { go(page, "pairing", .top) } }
                .onChange(of: model.radio) { if $0 != .quiet { go(page, "pairing", .top) } }
                .onChange(of: model.explainsSending) { if $0 { go(page, "sending", .top) } }
                .onChange(of: model.phase) { if case .opening = $0 { go(page, "state", .center) } }
                .onChange(of: model.problem) { if $0 != nil { go(page, "problem", .center) } }
        }
    }

    /// Once what has just opened has its place: until then there is nowhere to go.
    private func go(_ page: ScrollViewProxy, _ id: String, _ where_: UnitPoint) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { page.scrollTo(id, anchor: where_) }
    }

    private var whole: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(Tx.t("title")).font(.title2.weight(.semibold))
                Label(Tx.t("readOnly"), systemImage: "lock").foregroundStyle(.secondary)
                if model.simulated { Label(Tx.t("simulated"), systemImage: "wand.and.stars").foregroundStyle(.orange) }
                Cards(model: model)
                Text(Tx.t("byWifi")).font(.headline)
                VStack(alignment: .leading, spacing: 14) {
                    step(1, Tx.t("step1"))
                    step(2, Tx.t("step2"), note: Tx.t(model.mayBeOnCamera ? "network.yes" : "network.no"), done: model.mayBeOnCamera)
                    step(3, Tx.t("step3"))
                }
                HStack {
                    switch model.phase {
                    case .idle:
                        Button(Tx.t(model.problem == nil ? "connect" : "retry")) { Task { await model.connect() } }
                            .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                    case let .opening(s):
                        ProgressView().controlSize(.small)
                        Text(Tx.step(s)).monospacedDigit().fontWeight([.waitingForOK, .registered].contains(s) ? .semibold : .regular)
                        Button(Tx.t("stop")) { model.stop() }
                    default:
                        ProgressView().controlSize(.small)
                        Text(Tx.t("s.closing"))
                    }
                }
                .frame(minHeight: 32)
                .id("state")
                if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).id("problem") }
                if Waker.possible { Pairing(model: model).id("pairing") }
                DisclosureGroup(Tx.t("bySending"), isExpanded: $model.explainsSending) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(Tx.t("send.what")).font(.callout).foregroundStyle(.secondary)
                        step(1, Tx.t("send.1"))
                        step(2, Tx.t("send.2"))
                        step(3, Tx.t("send.3"))
                        Button(Tx.t("send.wait")) { Task { await model.connect(.autoSave) } }.controlSize(.large).disabled(model.phase != .idle)
                    }
                    .padding(.top, 10)
                }
                .id("sending")
                Text(Tx.t("noInternet")).font(.callout).foregroundStyle(.secondary)
                Text(Tx.t("originals")).font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }

    private func step(_ n: Int, _ text: String, note: String? = nil, done: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle").font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(text)
                if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }
        }
    }
}

/// For cameras that hide their Wi-Fi: they are asked for it over Bluetooth, and it is the person who joins it.
struct Pairing: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        DisclosureGroup(Tx.t("byPairing"), isExpanded: $model.explainsPairing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(Tx.t("pair.what")).font(.callout).foregroundStyle(.secondary)
                switch model.radio {
                case .quiet:
                    ForEach(model.paired) { c in
                        HStack {
                            Button(String(format: Tx.t("pair.wake"), c.name)) { Task { await model.wake(c) } }.controlSize(.large)
                            Button(Tx.t("pair.forget")) { model.forget(c) }.buttonStyle(.link)
                        }
                    }
                    Label(Tx.t("pair.warning"), systemImage: "info.circle").font(.callout)
                    Button(Tx.t("pair.new")) { Task { await model.pair() } }.controlSize(.large)
                case let .working(s):
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(Tx.t("s.radio.\(s)")).fontWeight(s == .comparing ? .semibold : .regular)
                        Button(Tx.t("stop")) { model.stopRadio() }
                    }
                case let .on(n):
                    Text(Tx.t(n.password == nil ? "pair.on.open" : "pair.on"))
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        GridRow { Text(Tx.t("pair.network")).foregroundStyle(.secondary); copied(n.name) }
                        if let p = n.password { GridRow { Text(Tx.t("pair.password")).foregroundStyle(.secondary); copied(p) } }
                    }
                    HStack {
                        Button(Tx.t("connect")) { Task { await model.connect() } }.buttonStyle(.borderedProminent).controlSize(.large)
                        Button(Tx.t("stop")) { model.stopRadio() }
                    }
                }
            }
            .padding(.top, 10)
            .disabled(model.phase != .idle)
        }
    }

    private func copied(_ s: String) -> some View {
        HStack {
            Text(s).font(.body.monospaced()).textSelection(.enabled)
            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help(Tx.t("pair.copy")).accessibilityLabel(Tx.t("pair.copy"))
        }
    }
}

/// By cable, or with the card in the Mac: the shortest way, and the only one for the RAF files of many cameras.
struct Cards: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Tx.t("byCable")).font(.headline)
            ForEach(model.connected) { c in
                Button { Task { await model.connect(.cable(c)) } } label: { Label(String(format: Tx.t("open"), c.name), systemImage: "sdcard") }
                    .controlSize(.large).disabled(model.phase != .idle)
            }
            Text(Tx.t(model.connected.isEmpty ? "cable.none" : "cable.some")).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct Gallery: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if model.phase == .idle { Button { model.forget() } label: { Label(Tx.t("back"), systemImage: "chevron.left") } }
                Text(model.camera).font(.headline)
                Text(String(format: Tx.t("photos"), model.rows.count)).foregroundStyle(.secondary)
                Spacer()
                Button(Tx.t(model.chosenSeen ? "selectNone" : "selectAll")) { if model.chosenSeen { model.chooseNone() } else { model.chooseAll() } }
                    .disabled(model.phase != .ready || !model.chosenSeen && !model.canChooseAll)
                if model.phase == .idle {
                    Button(Tx.t("connect")) { Task { await model.connect(model.route) } }
                } else {
                    Button(Tx.t("disconnect")) { Task { await model.disconnect() } }.disabled(model.phase != .ready)
                }
            }
            .padding([.horizontal, .top], 12).padding(.bottom, 6)
            Kinds(model: model).padding(.horizontal, 12).padding(.bottom, 8)
            if model.rows.isEmpty && model.phase == .ready {
                Text(Tx.t("empty")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if model.shown.isEmpty && !model.listed {               // nothing of the chosen kind yet: it says that it is still looking
                Text(String(format: Tx.t("listing"), model.told, model.rows.count)).monospacedDigit().foregroundStyle(.secondary).padding(.top, 24)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 14) {
                    ForEach(model.shown) { r in
                        Cell(row: r, chosen: model.selection.contains(r.id)).onTapGesture { toggle(r.id) }
                            .onAppear { model.seen(r.id) }.onDisappear { model.gone(r.id) }
                    }
                }
                .padding(12)
            }
        }
    }

    private func toggle(_ id: UInt32) {
        guard model.phase == .ready else { return }
        if model.selection.remove(id) == nil { model.selection.insert(id) }
    }
}

/// Which kinds of file are seen. What is hidden is not copied with «Copy new»; what had been chosen by hand is, and the button says so.
struct Kinds: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        HStack(spacing: 16) {
            Text(Tx.t("see")).foregroundStyle(.secondary)
            ForEach(Item.Kind.allCases.filter { $0 != .heif || model.count($0) > 0 }, id: \.self) { k in
                Toggle(isOn: Binding(get: { !model.hidden.contains(k) }, set: { model.show(k, $0) })) {
                    Text("\(k == .film ? Tx.t("films") : k.rawValue) \(model.count(k))").monospacedDigit()
                }
                .toggleStyle(.checkbox)
            }
            .disabled(model.phase == .copying)
            if model.kept > 0 { Text(String(format: Tx.t("kept"), model.kept)).foregroundStyle(.secondary).monospacedDigit() }
            Spacer()
        }
        .font(.callout)
    }
}

private struct Tight: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 3) { c.icon.imageScale(.small); c.title } }
}

extension Item {
    /// How long a film lasts, as «0:07» or «1:02:03». Never «0:00»: what is not known is not shown.
    var lasts: String? {
        guard kind == .film, let seconds, seconds > 0, seconds < 360_000 else { return nil }
        let s = max(1, Int(seconds.rounded()))
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

struct Cell: View {
    let row: LinkModel.Row
    let chosen: Bool
    private var name: String { row.item?.name ?? "…" }

    var body: some View {
        VStack(spacing: 5) {
            // The place is as tall as an upright photo needs, whatever comes: nothing moves while the miniatures arrive.
            Color.clear.aspectRatio(1, contentMode: .fit).overlay(alignment: .bottom) {
                Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
                    .overlay {
                        if let t = row.thumbnail { Image(nsImage: t).resizable() } else { Image(systemName: row.item?.kind == .film ? "film" : "photo").foregroundStyle(.tertiary) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(alignment: .bottomLeading) {
                        if let t = row.item?.lasts {
                            Label(t, systemImage: "play.fill").labelStyle(Tight()).font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.65), in: Capsule()).padding(4)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if row.already { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .green).padding(5) }
                    }
                    .overlay { if chosen { RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 3) } }
                    .aspectRatio(row.thumbnail.map { $0.size.width / max(1, $0.size.height) } ?? 3 / 2, contentMode: .fit)
            }
            Text(name).font(.caption).lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + (row.item?.lasts.map { ", " + $0 } ?? "") + (row.already ? ", " + Tx.t("already") : ""))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .help(row.already ? Tx.t("already") : name)
    }
}

struct BottomBar: View {
    @ObservedObject var model: LinkModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.result, id: \.self) { Text($0).font(.callout) }
            if case let .returning(s) = model.phase {
                if model.route == .wifi { Label(Tx.t(s == .waitingForOK ? "s.waitingForOK" : "s.returning"), systemImage: "moon.zzz").font(.callout) } else {
                    Label(Tx.t(model.route == .autoSave ? "send.waiting" : "unplugged.waiting"), systemImage: "cable.connector.slash").font(.callout)
                }
            }
            if [.idle, .ready].contains(model.phase), !model.rows.isEmpty, let p = model.problem {
                Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
            }
            HStack(spacing: 10) {
                Text(Tx.t("folder"))
                Text(model.folder.path(percentEncoded: false).replacingOccurrences(of: SessionLog.home, with: "~")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button(Tx.t("choose")) { choose() }.disabled(model.phase == .copying)
                Button(Tx.t("show")) { NSWorkspace.shared.open(model.folder) }.disabled(!FileManager.default.fileExists(atPath: model.folder.path))
                if let p = model.placing {
                    ProgressView().controlSize(.small)
                    Text(String(format: Tx.t("places.doing"), p.index, p.of)).monospacedDigit()
                    Button(Tx.t("stop")) { model.stopPlaces() }
                } else {
                    Button(Tx.t("places")) { track() }.help(Tx.t("places.what")).disabled(model.phase == .copying)
                }
                Spacer()
                switch model.phase {
                case .copying:
                    ProgressView(value: model.copying.fraction).frame(width: 90)
                    Text(String(format: Tx.t("copying"), model.copying.index, model.copying.of, model.copying.name)).monospacedDigit()
                    Button(Tx.t("stop")) { model.stop() }
                case .returning:
                    ProgressView().controlSize(.small)
                    Button(Tx.t("stop")) { model.stop() }
                case .ready:
                    if !model.listed {
                        Text(String(format: Tx.t("listing"), model.told, model.rows.count)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Button(Tx.t("copyNew")) { Task { await model.copy(model.newOnes) } }.disabled(!model.listed || model.newOnes.isEmpty)
                    Button(String(format: Tx.t("copy"), model.selection.count) + (model.chosenUnseen > 0 ? String(format: Tx.t("copy.unseen"), model.chosenUnseen) : "")) {
                        Task { await model.copy(model.rows.map(\.id).filter(model.selection.contains)) }
                    }
                    .buttonStyle(.borderedProminent).disabled(model.selection.isEmpty)
                default:
                    if let u = model.log?.url { Button(Tx.t("log")) { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
                    LanguagePicker()
                }
            }
        }
        .padding(12)
    }

    private func track() {
        let p = NSOpenPanel()
        (p.canChooseDirectories, p.canChooseFiles, p.message) = (false, true, Tx.t("places.what"))
        p.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        if p.runModal() == .OK, let u = p.url { Task { await model.addPlaces(u) } }
    }

    private func choose() {
        let p = NSOpenPanel()
        (p.canChooseDirectories, p.canChooseFiles, p.canCreateDirectories, p.directoryURL) = (true, false, true, model.folder)
        if p.runModal() == .OK, let u = p.url { model.folder = u }
    }
}

struct LanguagePicker: View {
    @AppStorage(Tx.languageKey) private var language = Language.en.rawValue
    var body: some View {
        Picker(Tx.t("language"), selection: $language) { ForEach(Language.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) } }
            .labelsHidden().fixedSize()
    }
}
