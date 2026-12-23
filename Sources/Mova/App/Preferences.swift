import Foundation
import Observation

/// Which single key (tapped alone) triggers a forward cycle.
enum TriggerKey: String, CaseIterable, Identifiable {
    case fnGlobe        // 🌐 / fn
    case rightCommand
    case rightOption
    case leftOption
    case capsLock

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fnGlobe: return "🌐 / fn"
        case .rightCommand: return "Right ⌘"
        case .rightOption: return "Right ⌥"
        case .leftOption: return "Left ⌥"
        case .capsLock: return "Caps Lock"
        }
    }
}

/// Anchor for the compact switch HUD.
enum HUDAnchor: String, CaseIterable, Identifiable {
    case center
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case nearIndicator   // next to the menu-bar language indicator

    var id: String { rawValue }

    var label: String {
        switch self {
        case .center: return "Screen center"
        case .topLeft: return "Top-left"
        case .topRight: return "Top-right"
        case .bottomLeft: return "Bottom-left"
        case .bottomRight: return "Bottom-right"
        case .nearIndicator: return "Near menu-bar indicator"
        }
    }
}

/// App-wide, persisted user settings. Every feature is individually toggleable.
///
/// `@Observable` drives SwiftUI; each stored property mirrors to `UserDefaults`
/// on change via `didSet`.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    // MARK: Switching

    var triggerKey: TriggerKey {
        didSet { store(triggerKey.rawValue, .triggerKey) }
    }

    /// Max hold duration (seconds) still counted as a "tap" rather than a
    /// modifier hold. Above this, or if another key is pressed, we do nothing.
    var tapMaxDuration: Double {
        didSet { store(tapMaxDuration, .tapMaxDuration) }
    }

    /// Forward-only cycling (Windows-style). Kept as a flag for a future
    /// "reverse with Shift" option.
    var forwardOnly: Bool {
        didSet { store(forwardOnly, .forwardOnly) }
    }

    // MARK: HUD

    var hudEnabled: Bool {
        didSet { store(hudEnabled, .hudEnabled) }
    }

    var hudAnchor: HUDAnchor {
        didSet { store(hudAnchor.rawValue, .hudAnchor) }
    }

    /// When on, the HUD shows next to the text/mouse cursor; `hudAnchor` is the
    /// fallback used when a cursor position can't be resolved.
    var hudPreferCursor: Bool {
        didSet { store(hudPreferCursor, .hudPreferCursor) }
    }

    /// Seconds the HUD stays visible.
    var hudDuration: Double {
        didSet { store(hudDuration, .hudDuration) }
    }

    /// Keeps the native macOS at-caret language badge switched off. Independent
    /// of our own caret badge.
    var hideNativeBadge: Bool {
        didSet { store(hideNativeBadge, .hideNativeBadge) }
    }

    // MARK: Optional features

    var directHotkeysEnabled: Bool {
        didSet { store(directHotkeysEnabled, .directHotkeysEnabled) }
    }

    var perAppMemoryEnabled: Bool {
        didSet { store(perAppMemoryEnabled, .perAppMemoryEnabled) }
    }

    var puntoEnabled: Bool {
        didSet { store(puntoEnabled, .puntoEnabled) }
    }

    var soundOnSwitch: Bool {
        didSet { store(soundOnSwitch, .soundOnSwitch) }
    }

    var launchAtLogin: Bool {
        didSet { store(launchAtLogin, .launchAtLogin) }
    }

    // MARK: Init

    private init() {
        let d = UserDefaults.standard
        triggerKey = TriggerKey(rawValue: d.string(forKey: Key.triggerKey.rawValue) ?? "")
            ?? .fnGlobe
        tapMaxDuration = d.object(forKey: Key.tapMaxDuration.rawValue) as? Double ?? 0.25
        forwardOnly = d.object(forKey: Key.forwardOnly.rawValue) as? Bool ?? true
        hudEnabled = d.object(forKey: Key.hudEnabled.rawValue) as? Bool ?? true
        hudAnchor = HUDAnchor(rawValue: d.string(forKey: Key.hudAnchor.rawValue) ?? "")
            ?? .nearIndicator
        hudPreferCursor = d.object(forKey: Key.hudPreferCursor.rawValue) as? Bool ?? false
        hudDuration = d.object(forKey: Key.hudDuration.rawValue) as? Double ?? 0.8
        hideNativeBadge = d.object(forKey: Key.hideNativeBadge.rawValue) as? Bool ?? true
        directHotkeysEnabled = d.object(forKey: Key.directHotkeysEnabled.rawValue) as? Bool ?? false
        perAppMemoryEnabled = d.object(forKey: Key.perAppMemoryEnabled.rawValue) as? Bool ?? false
        puntoEnabled = d.object(forKey: Key.puntoEnabled.rawValue) as? Bool ?? false
        soundOnSwitch = d.object(forKey: Key.soundOnSwitch.rawValue) as? Bool ?? false
        launchAtLogin = d.object(forKey: Key.launchAtLogin.rawValue) as? Bool ?? false
    }

    // MARK: Persistence

    private enum Key: String {
        case triggerKey, tapMaxDuration, forwardOnly
        case hudEnabled, hudAnchor, hudPreferCursor, hudDuration, hideNativeBadge
        case directHotkeysEnabled, perAppMemoryEnabled, puntoEnabled, soundOnSwitch
        case launchAtLogin
    }

    private func store(_ value: Any, _ key: Key) {
        UserDefaults.standard.set(value, forKey: key.rawValue)
    }
}
