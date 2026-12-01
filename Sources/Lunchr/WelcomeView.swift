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
    @State private var spotlight = SpotlightShortcut.current

    private var key: String { state.config.hotKey.label }
    private var blocked: Bool { state.hotKeyFailed || spotlight == state.config.hotKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(blocked ? "Lunchr needs a shortcut" : "Lunchr is running").font(.title2.bold())
                    Text("It lives in the menu bar, not the Dock.").foregroundStyle(.secondary)
                }
            }

            if state.hotKeyFailed {
                problem("Another app is using \(key). Choose a different shortcut.")
            } else if spotlight == state.config.hotKey {
                problem("Spotlight also uses \(key). Choose a different shortcut, or turn off Spotlight's in Keyboard Shortcuts › Spotlight.")
            } else {
                Text("Press **\(key)** in any app, type a few letters of an app's name, and press Return.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            LabeledContent("Shortcut") { HotKeyRecorder(state: state) }
            Toggle("Open Lunchr at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in
                    guard on != (SMAppService.mainApp.status == .enabled) else { return }
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                }

            HStack {
                Button("Settings…", action: onSettings)
                Spacer()
                Button(blocked ? "Close" : "Try It", action: onTry).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            spotlight = SpotlightShortcut.current
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }
}
