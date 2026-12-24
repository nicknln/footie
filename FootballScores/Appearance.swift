import AppKit

/// Whether the app follows the Mac's light or dark appearance, or always uses one.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"

    /// The saved choice.
    static var saved: Appearance {
        UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .system
    }

    var id: Self { self }

    var name: String {
        switch self {
        case .system: "Match system"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Switches to the opposite of what's on screen now, and remembers it.
    @MainActor static func toggle() {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let new = isDark ? Appearance.light : .dark
        UserDefaults.standard.set(new.rawValue, forKey: key)
        new.apply()
    }

    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
