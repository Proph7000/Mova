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

    /// Posts ⌃⌥Space — macOS "Select next source in Input menu" `steps` times
    /// within one ⌃⌥ hold, so macOS lands directly on the final source.
    ///
    /// The modifiers are pressed and released as real key events, not just set
    /// as flags on Space: macOS keeps its switcher open until it sees ⌃⌥ go up.
    /// Without the release, the next Shift/Cmd press closed it instead, which
    /// switched the layout once more and swallowed the following fn press.
    static func postNextInputSource(steps count: Int = 1) {
        let control: CGKeyCode = 59 // kVK_Control
        let option: CGKeyCode = 58 // kVK_Option
        let space: CGKeyCode = 49 // kVK_Space
        let both: CGEventFlags = [.maskControl, .maskAlternate]
        typealias Step = (key: CGKeyCode, down: Bool, flags: CGEventFlags)
        let press: [Step] = [(control, true, .maskControl), (option, true, both)]
        let tapSpace: [Step] = [(space, true, both), (space, false, both)]
        let release: [Step] = [(option, false, .maskControl), (control, false, [])]
        let steps = press + (0..<max(1, count)).flatMap { _ in tapSpace } + release
        let source = CGEventSource(stateID: .combinedSessionState)
        let events = steps.compactMap { step -> CGEvent? in
            let event = CGEvent(keyboardEventSource: source, virtualKey: step.key, keyDown: step.down)
            event?.flags = step.flags
            event?.setIntegerValueField(.eventSourceUserData, value: magic)
            return event
        }
        // All or nothing: a partial sequence would leave a modifier stuck.
        guard events.count == steps.count else { return }
        events.forEach { $0.post(tap: .cghidEventTap) }
    }
}
