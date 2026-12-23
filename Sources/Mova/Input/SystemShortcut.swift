import CoreGraphics
import Foundation

/// Synthesizes system keyboard shortcuts. We use this to trigger macOS's own
/// input-source switching (so it's a genuine native switch, not a programmatic
/// `TISSelectInputSource`).
enum SystemShortcut {
    /// Marker written into synthesized events so our own event tap can ignore
    /// them (avoids re-processing / loops).
    static let magic: Int64 = 0x4D4F5641 // "MOVA"

    /// Whether "Press 🌐 key to" is set to "Change Input Source" (value 1).
    static var systemSwitchesOnFn: Bool {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, domain) as? Int == 1
    }

    /// Posts ⌃⌥Space — macOS "Select next source in Input menu" (forward cycle).
    static func postNextInputSource() {
        let space: CGKeyCode = 49 // kVK_Space
        let flags: CGEventFlags = [.maskControl, .maskAlternate]
        let source = CGEventSource(stateID: .combinedSessionState)

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: space, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: space, keyDown: false)
        else { return }

        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: magic)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
