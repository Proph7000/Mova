import Carbon
import Foundation

/// A single selectable keyboard input source (a layout / language).
struct InputSource: Identifiable, Equatable {
    let id: String          // kTISPropertyInputSourceID, e.g. "com.apple.keylayout.US"
    let localizedName: String
    let languageCode: String? // BCP-47 primary language, e.g. "en", "uk", "ru"
    let tisRef: TISInputSource

    /// Compact two-letter code shown in the HUD and menu bar (e.g. "EN").
    var shortCode: String {
        if let lang = languageCode, lang.count >= 2 {
            return String(lang.prefix(2)).uppercased()
        }
        // Fall back to the last path component of the source id.
        let tail = id.split(separator: ".").last.map(String.init) ?? id
        return String(tail.prefix(2)).uppercased()
    }

    static func == (lhs: InputSource, rhs: InputSource) -> Bool {
        lhs.id == rhs.id
    }
}

/// Thin wrapper over the Carbon Text Input Sources (TIS) API.
///
/// Owns the *ordered* list of enabled keyboard sources so cycling is always
/// deterministic and forward-only (Windows-style), never "back to previous".
@MainActor
final class InputSourceManager {
    /// Enabled, selectable keyboard sources in stable system order.
    private(set) var sources: [InputSource] = []

    init() {
        reload()
    }

    /// Rebuilds the source list. Call when the set of enabled layouts changes.
    func reload() {
        sources = Self.enabledKeyboardSources()
    }

    var current: InputSource? {
        guard let ref = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        let id = Self.stringProperty(ref, kTISPropertyInputSourceID) ?? ""
        return sources.first { $0.id == id } ?? Self.makeSource(ref)
    }

    /// Index of the current source in the ordered list, if present.
    private var currentIndex: Int? {
        guard let cur = current else { return nil }
        return sources.firstIndex(of: cur)
    }

    /// Selects the next source in the ordered list, wrapping around.
    /// `direction`: +1 forward (default), -1 backward.
    @discardableResult
    func cycle(direction: Int = 1) -> InputSource? {
        guard !sources.isEmpty else { return nil }
        let base = currentIndex ?? -1
        let count = sources.count
        let next = ((base + direction) % count + count) % count
        return select(sources[next])
    }

    /// Selects a specific source by index (used by direct-language hotkeys).
    @discardableResult
    func select(index: Int) -> InputSource? {
        guard sources.indices.contains(index) else { return nil }
        return select(sources[index])
    }

    @discardableResult
    func select(_ source: InputSource) -> InputSource? {
        let status = TISSelectInputSource(source.tisRef)
        return status == noErr ? source : nil
    }

    // MARK: - TIS bridging

    private static func enabledKeyboardSources() -> [InputSource] {
        // Ask only for enabled sources (includeAllInstalled == false).
        guard let cfList = TISCreateInputSourceList(nil, false)?.takeRetainedValue()
        else { return [] }
        let list = cfList as NSArray

        var result: [InputSource] = []
        for element in list {
            let ref = element as! TISInputSource
            guard isSelectableKeyboard(ref) else { continue }
            result.append(makeSource(ref))
        }
        return result
    }

    private static func isSelectableKeyboard(_ ref: TISInputSource) -> Bool {
        let category = stringProperty(ref, kTISPropertyInputSourceCategory)
        guard category == (kTISCategoryKeyboardInputSource as String) else { return false }
        return boolProperty(ref, kTISPropertyInputSourceIsSelectCapable)
            && boolProperty(ref, kTISPropertyInputSourceIsEnabled)
    }

    private static func makeSource(_ ref: TISInputSource) -> InputSource {
        InputSource(
            id: stringProperty(ref, kTISPropertyInputSourceID) ?? UUID().uuidString,
            localizedName: stringProperty(ref, kTISPropertyLocalizedName) ?? "Unknown",
            languageCode: firstLanguage(ref),
            tisRef: ref
        )
    }

    private static func stringProperty(_ ref: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(ref, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private static func boolProperty(_ ref: TISInputSource, _ key: CFString) -> Bool {
        guard let ptr = TISGetInputSourceProperty(ref, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(ptr).takeUnretainedValue())
    }

    private static func firstLanguage(_ ref: TISInputSource) -> String? {
        guard let ptr = TISGetInputSourceProperty(ref, kTISPropertyInputSourceLanguages)
        else { return nil }
        let langs = Unmanaged<CFArray>.fromOpaque(ptr).takeUnretainedValue() as NSArray
        return langs.firstObject as? String
    }
}
