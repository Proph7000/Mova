import AppKit
import ApplicationServices
import Observation
import SwiftUI

/// Resolves the text caret's on-screen rect via the Accessibility API, so the
/// cursor-following HUD sits at the text insertion point. Returns nil when the
/// focused app doesn't expose it (then the HUD falls back to the mouse).
private enum CaretLocator {
    static func caretRectCocoa() -> NSRect? {
        let system = AXUIElementCreateSystemWide()

        // Chromium/Electron apps only expose their full AX tree (with text
        // bounds) once an AX client asks via "AXManualAccessibility". Native
        // apps ignore this. Set it on the focused app so we can read the caret.
        var appRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &appRef) == .success,
           let app = appRef, CFGetTypeID(app) == AXUIElementGetTypeID() {
            AXUIElementSetAttributeValue(app as! AXUIElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focused = focusedRef,
              CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let range = rangeRef
        else { return nil }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, range, &boundsRef) == .success,
              let bounds = boundsRef
        else { return nil }

        var rect = CGRect.zero
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0
        else { return nil }

        // AX bounds are Quartz screen coords (top-left origin). Flip to Cocoa.
        guard let primary = NSScreen.screens.first else { return nil }
        let cocoaY = primary.frame.maxY - rect.maxY
        return NSRect(x: rect.minX, y: cocoaY, width: rect.width, height: rect.height)
    }
}

/// Backing state for the HUD. Kept alive across switches so the selection pill
/// can animate (slide) from one language to the next.
@MainActor
@Observable
final class HUDModel {
    var items: [String] = []
    var activeIndex = 0
}

/// Liquid-Glass switch HUD: all enabled languages as compact two-letter codes,
/// with a translucent selection pill that slides to the active one (iOS-style).
private struct HUDContent: View {
    let model: HUDModel
    @Namespace private var pillSpace

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.items.indices, id: \.self) { i in
                let isActive = i == model.activeIndex
                Text(model.items[i])
                    .font(.system(size: 20, weight: isActive ? .bold : .medium, design: .rounded))
                    .monospaced()
                    .kerning(0.5)
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .frame(minWidth: 30)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background {
                        if isActive {
                            // Translucent, frosted selection pill (iOS-like).
                            Capsule()
                                .fill(.white.opacity(0.28))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.30), lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "pill", in: pillSpace)
                        }
                    }
            }
        }
        .padding(6)
        .modifier(GlassPill())
        .fixedSize()
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: model.activeIndex)
    }
}

/// Applies the macOS 26 Liquid Glass material, falling back to a translucent
/// material on earlier systems.
private struct GlassPill: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
        }
    }
}

/// Visual style of a HUD instance.
enum HUDStyle { case strip, badge }

/// Compact single-language badge that mimics the native at-caret indicator:
/// current language only, blue background, small.
private struct CaretBadge: View {
    let model: HUDModel
    private var code: String {
        guard model.items.indices.contains(model.activeIndex) else { return "" }
        return model.items[model.activeIndex]
    }

    var body: some View {
        Text(code)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .monospaced()
            .kerning(0.3)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.blue, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .fixedSize()
    }
}

/// Picks the content view for a HUD instance's style.
private struct HUDRoot: View {
    let model: HUDModel
    let style: HUDStyle

    var body: some View {
        switch style {
        case .strip: HUDContent(model: model)
        case .badge: CaretBadge(model: model)
        }
    }
}

/// Manages the lifetime, content, and placement of the switch HUD panel.
@MainActor
final class HUDController {
    private let model = HUDModel()
    private var panel: NSPanel?
    private var hosting: NSHostingView<HUDRoot>?
    private var hideWorkItem: DispatchWorkItem?
    private var isVisible = false
    /// Content style for this instance (strip for the main HUD, badge for caret).
    var style: HUDStyle = .strip
    /// Label for diagnostics.
    var name = "hud"
    /// Bumped on every present. A scheduled/in-flight fade-out only completes if
    /// its generation is still current, so switching *during* the fade-out
    /// revives the HUD (with the new language) instead of letting it vanish.
    private var showGeneration = 0

    /// Where this HUD instance places itself. The coordinator runs one HUD
    /// anchored on screen (the main one) and, optionally, one pinned to the
    /// text caret (the replacement for the native at-caret badge).
    enum Placement { case anchored, caret }
    var placement: Placement = .anchored

    /// Screen frame of the menu-bar indicator, if known. Set by the coordinator
    /// so the `.nearIndicator` anchor can point at the real indicator.
    var indicatorFrame: NSRect?

    /// Shows the HUD with the full language list, `activeIndex` highlighted. If
    /// already visible, the pill slides to the new active language.
    func show(items: [String], activeIndex: Int, prefs: Preferences) {
        guard prefs.hudEnabled, !items.isEmpty else { return }
        let panel = ensurePanel()
        updateContent(items: items, activeIndex: activeIndex, on: panel)
        guard position(panel, prefs: prefs) else { return }
        present(panel, duration: prefs.hudDuration)
    }

    /// Makes the panel fully visible now — cancelling any in-flight fade-out —
    /// and (re)arms the hide timer.
    private func present(_ panel: NSPanel, duration: Double) {
        showGeneration &+= 1
        hideWorkItem?.cancel()
        panel.orderFrontRegardless()
        if panel.alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.1
                panel.animator().alphaValue = 1
            }
        }
        isVisible = true
        scheduleHide(after: duration)
    }

    // MARK: Content

    private func updateContent(items: [String], activeIndex: Int, on panel: NSPanel) {
        let itemsChanged = model.items != items
        model.items = items
        model.activeIndex = min(max(activeIndex, 0), max(0, items.count - 1))

        let hosting: NSHostingView<HUDRoot>
        if let existing = self.hosting {
            hosting = existing
        } else {
            hosting = NSHostingView(rootView: HUDRoot(model: model, style: style))
            self.hosting = hosting
            panel.contentView = hosting
        }

        if itemsChanged {
            let size = hosting.fittingSize
            hosting.frame = NSRect(origin: .zero, size: size)
            panel.setContentSize(size)
        }
    }

    // MARK: Panel

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 140, height: 56),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        self.panel = panel
        return panel
    }

    private func scheduleHide(after seconds: Double) {
        hideWorkItem?.cancel()
        let generation = showGeneration
        let item = DispatchWorkItem { [weak self] in self?.fadeOut(generation: generation) }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func fadeOut(generation: Int) {
        // A newer present() has superseded this hide → do nothing.
        guard generation == showGeneration, let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, generation == self.showGeneration else { return }
                panel?.orderOut(nil)
                self.isVisible = false
            }
        })
    }

    // MARK: Placement

    /// Positions the panel. Returns false if this HUD should not be shown at all
    /// (caret placement with no readable caret — we no longer fall back to the
    /// mouse).
    @discardableResult
    private func position(_ panel: NSPanel, prefs: Preferences) -> Bool {
        let size = panel.frame.size
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 24

        // Caret placement: sit right at the text caret. If the focused app does
        // not expose the caret, do NOT show (no mouse fallback).
        if placement == .caret {
            guard let caret = CaretLocator.caretRectCocoa() else { return false }
            let origin = NSPoint(x: caret.minX + 2, y: caret.minY - size.height - 1)
            panel.setFrameOrigin(clamp(origin, size: size, into: visible, margin: 4))
            return true
        }

        let origin: NSPoint
        switch prefs.hudAnchor {
        case .center:
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        case .topLeft:
            origin = NSPoint(x: visible.minX + margin, y: visible.maxY - size.height - margin)
        case .topRight:
            origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin)
        case .bottomLeft:
            origin = NSPoint(x: visible.minX + margin, y: visible.minY + margin)
        case .bottomRight:
            origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.minY + margin)
        case .nearIndicator:
            if let f = indicatorFrame {
                origin = NSPoint(x: f.midX - size.width / 2, y: f.minY - size.height - 6)
            } else {
                origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin)
            }
        }
        panel.setFrameOrigin(clamp(origin, size: size, into: visible, margin: 8))
        return true
    }

    private func clamp(_ origin: NSPoint, size: NSSize, into rect: NSRect, margin: CGFloat) -> NSPoint {
        let x = min(max(origin.x, rect.minX + margin), rect.maxX - size.width - margin)
        let y = min(max(origin.y, rect.minY + margin), rect.maxY - size.height - margin)
        return NSPoint(x: x, y: y)
    }
}
