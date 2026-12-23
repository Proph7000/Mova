import SwiftUI

/// The preferences window (⌘,). Every feature is an explicit, optional toggle.
struct SettingsView: View {
    @Bindable private var prefs = Preferences.shared
    private var coordinator = SwitchCoordinator.shared

    var body: some View {
        TabView {
            switchingTab.tabItem { Label("Switching", systemImage: "globe") }
            hudTab.tabItem { Label("HUD", systemImage: "rectangle.badge.checkmark") }
            featuresTab.tabItem { Label("Features", systemImage: "slider.horizontal.3") }
        }
        .frame(width: 460, height: 380)
    }

    // MARK: Switching

    private var switchingTab: some View {
        Form {
            Section {
                Picker("Switch key (tap alone)", selection: $prefs.triggerKey) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.label).tag(key)
                    }
                }
                if prefs.triggerKey == .fnGlobe {
                    Text("Set System Settings → Keyboard → “Press 🌐 to” → **Do Nothing** so Mova can cycle forward. Otherwise macOS switches by its own rules and Mova only shows the badge.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Tap window") {
                    VStack(alignment: .leading) {
                        Slider(value: $prefs.tapMaxDuration, in: 0.12...0.5, step: 0.01)
                        Text("\(Int(prefs.tapMaxDuration * 1000)) ms — longer holds count as a shortcut, not a switch")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Always cycle forward (Windows-style)", isOn: $prefs.forwardOnly)
                    .disabled(true)
            } header: {
                Text("Trigger")
            }

            Section {
                LabeledContent("Accessibility permission") {
                    HStack {
                        Circle()
                            .fill(coordinator.tapActive ? .green : .orange)
                            .frame(width: 8, height: 8)
                        Text(coordinator.tapActive ? "Granted" : "Needs permission")
                    }
                }
                HStack {
                    Button("Open Accessibility settings") { AccessibilityGate.openSettings() }
                    Button("Re-check") { coordinator.retryTap() }
                }
            } header: {
                Text("Permission")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: HUD

    private var hudTab: some View {
        Form {
            Section {
                Toggle("Show HUD on switch", isOn: $prefs.hudEnabled)
                Picker("Main HUD position", selection: $prefs.hudAnchor) {
                    ForEach(HUDAnchor.allCases) { anchor in
                        Text(anchor.label).tag(anchor)
                    }
                }
                .disabled(!prefs.hudEnabled)
                Toggle("Also show a compact indicator at the text caret", isOn: $prefs.hudPreferCursor)
                    .disabled(!prefs.hudEnabled)
                Text("Appears only in apps that expose the caret position.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Hide the native macOS badge at the caret", isOn: $prefs.hideNativeBadge)
                Text("Turning this on or off affects only apps opened afterwards. Reopen an app to see the change there, or log out and back in to apply it everywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Visible for") {
                    VStack(alignment: .leading) {
                        Slider(value: $prefs.hudDuration, in: 0.3...2.0, step: 0.1)
                        Text(String(format: "%.1f s", prefs.hudDuration))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!prefs.hudEnabled)
            } header: {
                Text("Compact HUD")
            } footer: {
                Text("The HUD shows the compact two-letter code (EN / UK / RU).")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Features

    private var featuresTab: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $prefs.launchAtLogin)
                Toggle("Direct language hotkeys (⌃1 / ⌃2 / ⌃3)", isOn: $prefs.directHotkeysEnabled)
                Toggle("Remember layout per app", isOn: $prefs.perAppMemoryEnabled)
                Toggle("Play a sound on switch", isOn: $prefs.soundOnSwitch)
            } header: {
                Text("Optional")
            }
            Section {
                Toggle("Re-type last word in the correct layout (experimental)", isOn: $prefs.puntoEnabled)
                    .disabled(true)
                Text("Punto-style re-typing is scaffolded but not active yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Coming soon")
            }
        }
        .formStyle(.grouped)
    }
}
