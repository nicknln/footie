import Foundation

/// Puts the app back to how it was when first opened. Notification and microphone permission belong
/// to macOS, which gives apps no way to clear them.
@MainActor
enum FactoryReset {
    static func run(_ store: ScoreStore) {
        let defaults = UserDefaults.standard
        // The rest are AppKit's own, such as where the window was.
        for key in (defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]).keys where !key.hasPrefix("NS") && !key.hasPrefix("com.apple.") {
            defaults.removeObject(forKey: key)
        }
        Zoom.shared.chosen = 1
        Appearance.saved.apply()
        Crest.clearDownloads()
        store.reset()
    }
}
