import AppKit
import ServiceManagement
import SwiftUI
import LunchrCore

/// Shown on the first launch, and on any launch where the shortcut can't be used.
struct WelcomeView: View {
    @ObservedObject var state: AppState
    let onSettings: () -> Void
    let onTry: () -> Void
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    private var key: String { state.config.hotKey.label }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.hotKeyFailed ? "Lunchr needs a shortcut" : "Lunchr is running").font(.title2.bold())
                    Text("It lives in the menu bar, not the Dock.").foregroundStyle(.secondary)
                }
            }

            if state.hotKeyFailed {
                Label("Another app is using \(key). Choose a different shortcut.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Press **\(key)** in any app, type a few letters of an app's name, and press Return.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            LabeledContent("Shortcut") { HotKeyRecorder(state: state) }
            if state.config.hotKey == .commandSpace { SpotlightTip() }
            Toggle("Open Lunchr at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in
                    guard on != (SMAppService.mainApp.status == .enabled) else { return }
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                }
            if state.homeAppsBlocked {
                LabeledContent {
                    Button("Allow…") { state.allowHomeApps() }
                } label: {
                    Text("Include apps in your own Applications folder")
                    Text("macOS asks you to choose it once.")
                }
            }

            HStack {
                Button("Settings…", action: onSettings)
                Spacer()
                Button(state.hotKeyFailed ? "Close" : "Try It", action: onTry).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

/// Spotlight's shortcut is ⌘Space unless it was turned off. The sandbox doesn't let Lunchr read
/// which, so choosing ⌘Space shows how to turn Spotlight's off.
struct SpotlightTip: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Spotlight uses ⌘Space too, unless you've turned it off: Keyboard Shortcuts › Spotlight › “Show Spotlight search”.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Keyboard Settings") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")!)
            }
        }
    }
}
