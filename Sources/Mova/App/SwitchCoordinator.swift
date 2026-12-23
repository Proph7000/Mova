import AppKit
import Carbon
import Observation

/// Central wiring: reads preferences, drives the event tap, performs the input
/// source switch, updates the HUD and the menu-bar indicator, and applies the
/// optional features (direct hotkeys, per-app memory, sound).
@MainActor
@Observable
final class SwitchCoordinator {
    static let shared = SwitchCoordinator()

    /// Single source of truth for the *actual* current input source. Both the
    /// menu-bar indicator and the menu checkmark read these, so they can never
    /// disagree. Kept fresh by an event tap, a system notification, and a poll.
    private(set) var currentCode: String = "??"
    private(set) var currentID: String?
    /// Whether the event tap is live (false until Accessibility is granted).
    private(set) var tapActive: Bool = false

    @ObservationIgnored private let prefs = Preferences.shared
    @ObservationIgnored private let sources = InputSourceManager()
    @ObservationIgnored private let tap = EventTapController()
    /// Main on-screen HUD (center/corner/indicator) — always shown.
    @ObservationIgnored private let centerHUD = HUDController()
    /// Compact HUD pinned to the text caret — our replacement for the native
    /// at-caret badge. Shown only when `hudPreferCursor` is on.
    @ObservationIgnored private let caretHUD = HUDController()
    @ObservationIgnored private let memory = PerAppMemory()
    @ObservationIgnored private let sound = SwitchSound()
    @ObservationIgnored private var pollTimer: Timer?

    /// The source we just selected ourselves. `TISSelectInputSource` does not
    /// update `TISCopyCurrentKeyboardInputSource` synchronously, so until the
    /// system confirms this id (or the timeout lapses) we ignore lagging TIS
    /// reads that would otherwise override our own switch.
    @ObservationIgnored private var expectedID: String?
    @ObservationIgnored private var expectedSince = Date.distantPast
    private static let expectedTimeout: TimeInterval = 1.2

    /// Where the latest cycle should land, until `verifyCycle` has checked it.
    @ObservationIgnored private var cycleTargetID: String?
    @ObservationIgnored private var cycleCheck: Task<Void, Never>?
    private static let cycleCheckDelay: Duration = .milliseconds(250)

    /// The source the HUD last announced. The HUD appears whenever the real
    /// source differs from it, no matter who switched (Mova, macOS, the menu).
    @ObservationIgnored private var announcedID: String?

    /// Set by the menu-bar controller so the HUD can anchor to the indicator.
    var indicatorFrame: NSRect? {
        didSet { centerHUD.indicatorFrame = indicatorFrame }
    }

    // MARK: Lifecycle

    func start() {
        centerHUD.name = "center"
        caretHUD.name = "caret"
        caretHUD.placement = .caret
        caretHUD.style = .badge
        refreshCurrent()
        centerHUD.prepare(items: sources.sources.map(\.shortCode))
        announcedID = currentID // don't announce the language we start with
        wireTap()
        applyConfig()
        observePreferences()
        observeSystemChanges()
        startPolling()

        AccessibilityGate.requestIfNeeded()
        tapActive = tap.start()
        Log.app.info("start(): AX trusted=\(AccessibilityGate.isTrusted) tapActive=\(self.tapActive) sources=\(self.sources.sources.count)")
    }

    /// Attempts to (re)start the tap — call after the user grants permission.
    func retryTap() {
        tapActive = tap.start()
    }

    /// Snapshot of enabled languages for the menu-bar list.
    var languageMenu: [InputSource] { sources.sources }

    // MARK: Actions

    func cycleNow() {
        // macOS already switches on fn itself → stay out of the way, otherwise
        // one press would switch twice. The HUD still announces the result.
        if prefs.triggerKey == .fnGlobe, SystemShortcut.systemSwitchesOnFn { return }
        // Trigger the SYSTEM's own "next input source" (⌃⌥Space) rather than
        // switching programmatically; the HUD follows the resulting change.
        //
        // macOS's "next" walks our list backwards (EN → RU → UK), so going one
        // forward (EN → UK → RU, as the HUD is laid out) takes count - 1 steps.
        let all = sources.sources
        guard all.count > 1 else { return }
        // A quick second press continues from the pending target, not from a
        // source the system hasn't switched away from yet.
        let baseID = cycleTargetID ?? sources.current?.id
        let base = all.firstIndex { $0.id == baseID } ?? -1
        let target = all[(base + 1) % all.count]
        cycleTargetID = target.id
        SystemShortcut.postNextInputSource(steps: all.count - 1)
        // Announce the target on press instead of waiting for macOS to confirm,
        // so the HUD and the sound come together. `verifyCycle` reconciles.
        currentCode = target.shortCode
        currentID = target.id
        announce(target.id)

        cycleCheck?.cancel()
        cycleCheck = Task { [weak self] in
            try? await Task.sleep(for: Self.cycleCheckDelay)
            guard !Task.isCancelled else { return }
            self?.verifyCycle()
        }
    }

    /// macOS's switcher occasionally stalls (it can take a second, or never
    /// commit). If the target isn't active by now, select it directly.
    private func verifyCycle() {
        guard let target = cycleTargetID else { return }
        cycleTargetID = nil
        guard sources.current?.id != target,
              let source = sources.sources.first(where: { $0.id == target })
        else { return }
        Log.app.info("cycle stalled; selecting \(source.shortCode, privacy: .public) directly")
        performSwitch { sources.select(source) }
    }

    func selectLanguage(index: Int) {
        performSwitch { sources.select(index: index) }
    }

    private func performSwitch(_ change: () -> InputSource?) {
        guard let selected = change() else { return }
        // Our switch is authoritative until the system confirms it.
        expectedID = selected.id
        expectedSince = Date()
        // Highlight the source we just selected. `TISSelectInputSource` does not
        // update `TISCopyCurrentKeyboardInputSource` synchronously, so a read-back
        // here would return the PREVIOUS source and desync the HUD. The system
        // notification + poll reconcile with reality afterwards (e.g. if anything
        // else also switched).
        currentCode = selected.shortCode
        currentID = selected.id
        announceIfChanged()
    }

    /// Announces the current source unless it already was, whoever switched.
    private func announceIfChanged() {
        guard let id = currentID, id != announcedID else { return }
        announce(id)
    }

    /// Shows the HUD and plays the sound.
    private func announce(_ id: String) {
        announcedID = id
        presentHUD(activeID: id)
        if prefs.soundOnSwitch { sound.play() }
        recordCurrentForFrontApp()
        Log.app.info("announce \(self.currentCode, privacy: .public)")
    }

    /// Renders the HUD(s) with the full language list, highlighting `activeID`.
    /// The main HUD always shows; the caret HUD shows when enabled.
    private func presentHUD(activeID: String?) {
        let all = sources.sources
        let index = all.firstIndex { $0.id == activeID } ?? 0
        let codes = all.map(\.shortCode)
        centerHUD.show(items: codes, activeIndex: index, prefs: prefs)
        CATransaction.flush() // draw now; the caret lookup and the sound may block
        if prefs.hudPreferCursor {
            caretHUD.show(items: codes, activeIndex: index, prefs: prefs)
        }
    }

    // MARK: Tap wiring

    private func wireTap() {
        tap.onTap = { [weak self] _ in
            // Callback fires on the main run loop → safe to hop onto the actor.
            MainActor.assumeIsolated { self?.cycleNow() }
        }
        tap.onDirectSelect = { [weak self] index in
            MainActor.assumeIsolated { self?.selectLanguage(index: index) }
        }
    }

    private func applyConfig() {
        tap.triggerKey = prefs.triggerKey
        tap.tapMaxDuration = prefs.tapMaxDuration
        tap.directHotkeysEnabled = prefs.directHotkeysEnabled
        centerHUD.indicatorFrame = indicatorFrame
        SystemBadge.setHidden(prefs.hideNativeBadge)
        LoginItem.setEnabled(prefs.launchAtLogin)
    }

    /// Keeps the tap's config snapshot in sync with preference edits.
    private func observePreferences() {
        withObservationTracking {
            _ = prefs.triggerKey
            _ = prefs.tapMaxDuration
            _ = prefs.directHotkeysEnabled
            _ = prefs.hideNativeBadge
            _ = prefs.launchAtLogin
        } onChange: {
            Task { @MainActor [weak self] in
                self?.applyConfig()
                self?.observePreferences()
            }
        }
    }

    // MARK: Freshness

    /// A low-cost heartbeat that (a) keeps the indicator/checkmark converged to
    /// the real current source even if a notification is missed, and (b) starts
    /// the tap automatically once Accessibility is granted — no manual re-check.
    /// `.common` mode lets it fire while a menu is open, so the checkmark tracks
    /// live.
    private func startPolling() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func tick() {
        refreshCurrent()
        announceIfChanged() // safety net for a missed notification
        if !tapActive, AccessibilityGate.isTrusted {
            tapActive = tap.start()
        }
    }

    /// Reads the live current source once and updates the observed state only on
    /// change (to avoid needless SwiftUI churn).
    private func refreshCurrent() {
        // Mid-cycle the system reports intermediate sources; show the target.
        guard cycleTargetID == nil else { return }
        let cur = sources.current

        // While waiting for our own switch to take effect, don't let a lagging
        // TIS read override it.
        if let expected = expectedID {
            if cur?.id == expected {
                expectedID = nil // system confirmed our switch
            } else if Date().timeIntervalSince(expectedSince) < Self.expectedTimeout {
                return // stale read during the settle window — keep our target
            } else {
                expectedID = nil // timed out — accept reality (e.g. external switch)
            }
        }

        let code = cur?.shortCode ?? "??"
        if code != currentCode { currentCode = code }
        if cur?.id != currentID { currentID = cur?.id }
    }

    // MARK: System notifications

    private func observeSystemChanges() {
        // Input source changed (by us or by anything else) → announce it.
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sources.reload()
                self.refreshCurrent()
                self.announceIfChanged()
            }
        }

        // App activated → restore its remembered layout (if the feature is on).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                if self?.prefs.hudPreferCursor == true { CaretLocator.prepareFrontmostApp() }
                self?.handleAppActivation(note)
            }
        }
    }

    private func handleAppActivation(_ note: Notification) {
        guard prefs.perAppMemoryEnabled,
              let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier,
              let remembered = memory.sourceID(for: bundleID),
              let target = sources.sources.first(where: { $0.id == remembered }),
              target.id != currentID
        else { return }
        _ = sources.select(target)
        refreshCurrent()
    }

    private func recordCurrentForFrontApp() {
        guard prefs.perAppMemoryEnabled,
              let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              let sourceID = currentID
        else { return }
        memory.remember(bundleID: bundleID, sourceID: sourceID)
    }
}
