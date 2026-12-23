import ApplicationServices
import CoreGraphics
import Foundation

/// Physical descriptor of a trigger key: the keycode of the modifier and the
/// `CGEventFlags` bit it toggles.
private struct KeySpec {
    let keyCode: Int64
    let flag: CGEventFlags
}

private extension TriggerKey {
    var spec: KeySpec {
        switch self {
        case .fnGlobe:      return KeySpec(keyCode: 63, flag: .maskSecondaryFn)
        case .rightCommand: return KeySpec(keyCode: 54, flag: .maskCommand)
        case .rightOption:  return KeySpec(keyCode: 61, flag: .maskAlternate)
        case .leftOption:   return KeySpec(keyCode: 58, flag: .maskAlternate)
        case .capsLock:     return KeySpec(keyCode: 57, flag: .maskAlphaShift)
        }
    }
}

/// Owns a session-level `CGEventTap` and turns raw key events into a single,
/// debounced "tap" signal.
///
/// Design goals driven by the macOS pain points:
///  - **No swallowed first press:** the tap is created once and *re-enabled*
///    whenever macOS disables it by timeout, so the first event after idle is
///    never lost.
///  - **Fire on release:** the trigger key is often the start of a shortcut, so
///    we only act on key-up, and only if it was a clean "tap alone" (no other
///    key in between, held < `tapMaxDuration`).
final class EventTapController {
    /// Called with a cycle direction (+1) when a clean tap is detected.
    var onTap: ((Int) -> Void)?
    /// Called with a 0-based language index for a direct hotkey (⌃1/⌃2/⌃3…).
    var onDirectSelect: ((Int) -> Void)?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Gesture state (only touched on the run-loop thread → main thread).
    private var armed = false
    private var pressedAt: CFTimeInterval = 0
    private var otherKeyDuringHold = false

    // Live config snapshot (updated from the coordinator on the main thread).
    var triggerKey: TriggerKey = .fnGlobe
    var tapMaxDuration: Double = 0.25
    var directHotkeysEnabled = false

    // MARK: Lifecycle

    /// Creates and installs the tap. Returns false if it could not be created
    /// (usually means Accessibility permission is missing).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            Log.tap.error("tapCreate FAILED; AXIsProcessTrusted=\(AXIsProcessTrusted())")
            return false
        }

        Log.tap.info("tapCreate OK; tap enabled")
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
    }

    // MARK: Event handling

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables the tap after a slow callback / heavy input; re-enable
        // it so we never miss the next (or "first") press.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // Ignore events we synthesized ourselves (e.g. the ⌃⌥Space we post to
        // trigger the system switch), so we never re-process them.
        if event.getIntegerValueField(.eventSourceUserData) == SystemShortcut.magic {
            return Unmanaged.passUnretained(event)
        }

        let spec = triggerKey.spec
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        switch type {
        case .keyDown:
            // A real key was pressed: any active hold is now a combo, not a tap.
            if armed { otherKeyDuringHold = true }
            handleDirectHotkey(event: event, keyCode: keyCode)

        case .flagsChanged:
            let hasTriggerFlag = event.flags.contains(spec.flag)
            let isTriggerKey = keyCode == spec.keyCode

            if isTriggerKey {
                if hasTriggerFlag {
                    // Trigger pressed down → start arming.
                    armed = true
                    otherKeyDuringHold = false
                    pressedAt = now()
                } else {
                    // Trigger released → decide tap vs hold.
                    let elapsed = now() - pressedAt
                    if armed, !otherKeyDuringHold, elapsed <= tapMaxDuration {
                        onTap?(1)
                    }
                    armed = false
                }
            } else if armed {
                // A different modifier moved while holding the trigger → combo.
                otherKeyDuringHold = true
            }

        default:
            break
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleDirectHotkey(event: CGEvent, keyCode: Int64) {
        guard directHotkeysEnabled else { return }
        // Default binding: ⌃1 / ⌃2 / ⌃3 … → language index 0/1/2…
        guard event.flags.contains(.maskControl) else { return }
        // Number-row keycodes 1..9 → 18,19,20,21,23,22,26,28,25
        let numberRow: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        if let index = numberRow.firstIndex(of: keyCode) {
            onDirectSelect?(index)
        }
    }

    private func now() -> CFTimeInterval {
        CFAbsoluteTimeGetCurrent()
    }
}
