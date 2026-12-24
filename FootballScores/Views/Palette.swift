import AppKit
import SwiftUI

/// The window's surfaces and accents, in light and dark. Text and symbols also have stronger
/// versions for the Mac's Increase Contrast setting.
enum Palette {
    static let window = color(light: (0.925, 0.93, 0.945), dark: (0.075, 0.08, 0.09))
    static let card = color(light: (1, 1, 1), dark: (0.125, 0.135, 0.15))
    static let raised = color(light: (0.925, 0.93, 0.945), dark: (0.17, 0.18, 0.215))
    static let selected = accent.opacity(0.25)
    /// The Mac's own accent colour, in the shade meant for white text.
    static let accent = Color(nsColor: .selectedContentBackgroundColor)
    /// Used instead of the system's secondary grey, which is too faint to read easily in light mode.
    static let secondaryText = color(light: (0.38, 0.38, 0.4), dark: (0.66, 0.66, 0.69),
                                     strongLight: (0.2, 0.2, 0.22), strongDark: (0.88, 0.88, 0.9))
    static let relegation = color(light: (0.76, 0.12, 0.12), dark: (1, 0.45, 0.42),
                                  strongLight: (0.58, 0, 0), strongDark: (1, 0.64, 0.62))
    /// Darker in light mode, where bright yellow disappears.
    static let star = color(light: (0.68, 0.44, 0), dark: (1, 0.84, 0.04),
                            strongLight: (0.5, 0.31, 0), strongDark: (1, 0.9, 0.35))
    static let link = color(light: (0, 0.36, 0.82), dark: (0.45, 0.68, 1),
                            strongLight: (0, 0.22, 0.6), strongDark: (0.68, 0.83, 1))
    /// Marks live matches and "now". Darker than the system green in light mode, so small text stays readable.
    static let live = color(light: (0, 0.47, 0.2), dark: (0.19, 0.82, 0.35),
                            strongLight: (0, 0.33, 0.13), strongDark: (0.5, 0.95, 0.6))

    private typealias RGB = (CGFloat, CGFloat, CGFloat)

    private static func color(light: RGB, dark: RGB, strongLight: RGB? = nil, strongDark: RGB? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let rgb = switch match {
            case .darkAqua: dark
            case .accessibilityHighContrastAqua: strongLight ?? light
            case .accessibilityHighContrastDarkAqua: strongDark ?? dark
            default: light
            }
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

extension ShapeStyle where Self == Color {
    static var live: Color { Palette.live }
}
