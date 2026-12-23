import CoreFoundation
import Foundation

/// Controls the native macOS at-caret input-source indicator via the global
/// Text Services setting `TSMLanguageIndicatorEnabled`.
///
/// Note: TSM caches this at process start, so a change only takes effect after
/// the affected apps are relaunched (or the next login).
enum SystemBadge {
    private static let key = "TSMLanguageIndicatorEnabled" as CFString

    /// `true` hides the native badge; `false` restores the macOS default.
    static func setHidden(_ hidden: Bool) {
        let value: CFPropertyList? = hidden ? (kCFBooleanFalse as CFPropertyList) : nil
        CFPreferencesSetValue(
            key, value,
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
    }

    /// Whether the native badge is currently disabled in preferences.
    static var isHidden: Bool {
        let value = CFPreferencesCopyValue(
            key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        return (value as? Bool) == false
    }
}
