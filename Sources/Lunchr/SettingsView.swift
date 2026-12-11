import AppKit
import ServiceManagement
import SwiftUI
import LunchrCore

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State var tab = 0
    @State private var showPreview = true
    let preview: (Bool) -> Void

    static let themesTab = 1
    private var previewing: Bool { showPreview && tab == Self.themesTab }

    var body: some View {
        TabView(selection: $tab) {
            GeneralTab(state: state).tabItem { Text("General") }.tag(0)
            ThemesTab(state: state, showPreview: $showPreview).tabItem { Text("Themes") }.tag(Self.themesTab)
            MemoryTab(state: state).tabItem { Text("Remembered") }.tag(2)
            HiddenTab(state: state).tabItem { Text("Hidden") }.tag(3)
        }
        .padding(12)
        .frame(width: 680, height: 580)
        .onChange(of: tab, initial: true) {
            state.editingThemeID = tab == Self.themesTab ? state.activeThemeID : nil
        }
        .onChange(of: previewing, initial: true) { preview(previewing) }
    }
}

private struct GeneralTab: View {
    @ObservedObject var state: AppState
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Shortcut") { HotKeyRecorder(state: state) }
                if state.hotKeyFailed {
                    Label("Another app is using \(state.config.hotKey.label). Choose a different one.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
                if state.config.hotKey == .commandSpace {
                    SpotlightTip()
                } else {
                    Button("Use ⌘Space instead") { state.config.hotKey = .commandSpace }
                }
            }
            Section {
                Toggle("Open at login", isOn: $atLogin)
                    .onChange(of: atLogin) { _, on in setLogin(on) }
                if let loginError { Text(loginError).foregroundStyle(.red) }
                Toggle("Show recent apps before typing", isOn: $state.config.showRecents)
                Picker("Reveal", selection: $state.config.reveal) {
                    Text("Off").tag(RevealStyle.off)
                    Text("Pop").tag(RevealStyle.pop)
                }
                LabeledContent("Results to show") {
                    HStack {
                        Slider(value: Binding(get: { Double(state.config.maxResults) },
                                              set: { state.config.maxResults = Int($0.rounded()) }),
                               in: 0...10, step: 1)
                        Text("\(state.config.maxResults)").monospacedDigit().frame(width: 20, alignment: .trailing)
                    }
                }
            }
            AppsSections(state: state)
            Section {
            } footer: {
                Text(Self.version).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            atLogin = SMAppService.mainApp.status == .enabled
        }
    }

    /// "Lunchr 1.0 (1)"
    static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "development build"
        let build = info["CFBundleVersion"] as? String
        return "Lunchr \(short)" + (build.map { " (\($0))" } ?? "")
    }()

    private func setLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct MemoryTab: View {
    @ObservedObject var state: AppState

    private struct Row: Identifiable {
        let query: String, path: String, pinned: Bool
        var id: String { query }
    }

    private var rows: [Row] {
        Set(state.memory.choices.keys).union(state.memory.pins.keys).sorted().compactMap { query in
            if let path = state.memory.pins[query] { return Row(query: query, path: path, pinned: true) }
            guard let path = state.memory.choices[query]?.max(by: { $0.value < $1.value })?.key else { return nil }
            return Row(query: query, path: path, pinned: false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                ContentUnavailableView(
                    "Nothing remembered yet", systemImage: "brain",
                    description: Text("Open an app from a search and it moves to the top for that search."))
            } else {
                List(rows) { row in
                    HStack {
                        Text(row.query).fontWeight(.medium).frame(width: 130, alignment: .leading).lineLimit(1)
                        Image(nsImage: state.icon(row.path)).resizable().frame(width: 18, height: 18)
                        Text(state.name(row.path)).lineLimit(1)
                        Spacer()
                        Button {
                            state.updateMemory {
                                if row.pinned { $0.unpin(row.query) } else { $0.pin(row.path, query: Query(row.query)) }
                            }
                        } label: { Image(systemName: row.pinned ? "pin.fill" : "pin") }
                            .help(row.pinned ? "Unpin" : "Always first for this search")
                        Button { state.updateMemory { $0.forget(row.query) } } label: { Image(systemName: "xmark") }
                            .help("Forget")
                    }
                    .buttonStyle(.borderless)
                }
                HStack {
                    Spacer()
                    Button("Forget Everything", role: .destructive) { confirmForget() }
                }
                .padding(12)
            }
        }
    }

    private func confirmForget() {
        let alert = NSAlert()
        alert.messageText = "Forget every remembered search?"
        alert.informativeText = "Pins and recent apps are cleared too."
        alert.addButton(withTitle: "Forget Everything").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { state.updateMemory { $0.forgetAll() } }
    }
}

private struct HiddenTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        if state.config.hidden.isEmpty {
            ContentUnavailableView(
                "No hidden apps", systemImage: "eye.slash",
                description: Text("Press ⌘H on a result to hide it from Lunchr."))
        } else {
            List(state.config.hidden, id: \.self) { path in
                HStack {
                    Image(nsImage: state.icon(path)).resizable().frame(width: 18, height: 18)
                    Text(state.name(path)).lineLimit(1)
                    Spacer()
                    Button("Show") { state.setHidden(path, false) }
                }
            }
        }
    }
}

/// Which apps Lunchr finds. Part of the General tab's form.
private struct AppsSections: View {
    @ObservedObject var state: AppState

    var body: some View {
        Group {
            Section {
                if state.homeAppsBlocked {
                    LabeledContent {
                        Button("Allow…") { state.allowHomeApps() }
                    } label: {
                        Text("User Applications Folder")
                        Text("Lunchr can't see the apps in it until you choose it once.")
                    }
                } else if state.homeAppsAllowed {
                    folderRow(AppScanner.homeApplications, title: "User Applications Folder")
                }
                ForEach(state.config.extraFolders, id: \.self) { folderRow($0) }
                Button("Add Folder…") { addFolder() }
            } header: {
                Text("Additional App Locations")
                Text("In addition to the main Applications folder, Lunchr can scan additional locations for apps.")
            }
            Section {
                LabeledContent {
                    HStack(spacing: 6) {
                        Text("\(state.config.scanDepth)").monospacedDigit()
                        Stepper("Scan depth", value: $state.config.scanDepth, in: AppScanner.depths)
                            .labelsHidden()
                    }
                } label: {
                    Text("Scan depth")
                    Text("How many levels of subfolders to look in for apps.")
                }
                LabeledContent("\(state.apps.count) apps found") { Button("Rescan") { state.rescan(redrawIcons: true) } }
            }
        }
    }

    private func folderRow(_ path: String, title: String? = nil) -> some View {
        // Not abbreviatingWithTildeInPath: in the sandbox that home is the app's container.
        let home = (AppScanner.homeApplications as NSString).deletingLastPathComponent
        let shown = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        return LabeledContent {
            Button { state.removeFolder(path) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Remove")
                .accessibilityLabel("Remove \(title ?? shown)")
        } label: {
            if let title {
                Text(title)
                Text(shown)
            } else {
                Text(shown)
            }
        }
    }

    private func addFolder() {
        guard let path = state.chooseFolder(message: "Choose a folder with apps in it."),
              path != AppScanner.homeApplications, !state.config.extraFolders.contains(path) else { return }
        state.config.extraFolders.append(path)
    }
}

/// Click, press a shortcut. Escape cancels.
struct HotKeyRecorder: View {
    @ObservedObject var state: AppState
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? state.config.hotKey.label : "Press a shortcut…") {
            monitor == nil ? start() : stop()
        }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        HotKeyCenter.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
            } else if let key = HotKey(event: event) {
                state.config.hotKey = key
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        state.registerHotKey()
    }
}
