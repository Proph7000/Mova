import Foundation

/// Remembers which input source was last active per application, so the layout
/// can be restored when you switch back to that app (Terminal→EN, Messages→UK…).
///
/// Pure storage; the coordinator drives it from app-activation notifications.
@MainActor
final class PerAppMemory {
    private var map: [String: String]
    private let defaultsKey = "perAppMemory.map"

    init() {
        map = (UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
    }

    func remember(bundleID: String, sourceID: String) {
        guard map[bundleID] != sourceID else { return }
        map[bundleID] = sourceID
        UserDefaults.standard.set(map, forKey: defaultsKey)
    }

    func sourceID(for bundleID: String) -> String? {
        map[bundleID]
    }
}
