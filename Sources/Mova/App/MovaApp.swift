import AppKit
import SwiftUI

@main
struct MovaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var coordinator = SwitchCoordinator.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            Text(coordinator.currentCode)
        }

        Settings {
            SettingsView()
        }
    }
}

/// Runs the app as a menu-bar agent (no Dock icon) and boots the coordinator.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        SwitchCoordinator.shared.start()
    }
}

/// The dropdown shown from the menu-bar indicator.
private struct MenuContent: View {
    private var coordinator = SwitchCoordinator.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(Array(coordinator.languageMenu.enumerated()), id: \.element.id) { index, source in
            Button {
                coordinator.selectLanguage(index: index)
            } label: {
                let mark = source.id == coordinator.currentID ? "✓ " : "   "
                Text("\(mark)\(source.shortCode) — \(source.localizedName)")
            }
        }

        Divider()

        Button("Settings…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Quit Mova") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}
