import Observation
import SwiftUI

/// How much larger pages are shown. The Mac has no system text size that apps like this one follow.
/// Pages really lay out larger, rather than being magnified, so clicks, VoiceOver and Voice Control stay in step.
@MainActor
@Observable
final class Zoom {
    static let shared = Zoom()
    nonisolated static let steps: [Double] = [1, 1.1, 1.25, 1.5, 1.75, 2]

    /// The size the user asked for.
    var chosen: Double {
        didSet {
            UserDefaults.standard.set(chosen, forKey: "zoom")
            update()
        }
    }
    /// The size in use, which is smaller when the window is too narrow for the chosen one.
    private(set) var scale = 1.0
    @ObservationIgnored private var width: CGFloat = 1200

    func fit(width: CGFloat) {
        self.width = width
        update()
    }

    private func update() {
        let new = Self.fitting(chosen, width: width)
        if new != scale { scale = new }
        let next = Self.larger(than: new)
        let grows = next > new && Self.fitting(next, width: width) == next
        if grows != canGrow { canGrow = grows }
    }

    /// Whether the next size up fits in the window.
    private(set) var canGrow = true

    private init() {
        let saved = UserDefaults.standard.double(forKey: "zoom")
        chosen = min(max(saved, Self.steps.first!), Self.steps.last!)
        update()
    }

    /// Pages need about 600 points of width at their normal size.
    nonisolated static func fitting(_ chosen: Double, width: CGFloat) -> Double {
        steps.last { $0 <= chosen && $0 * 600 <= width } ?? 1
    }

    nonisolated static func larger(than scale: Double) -> Double { steps.first { $0 > scale } ?? steps.last! }
    nonisolated static func smaller(than scale: Double) -> Double { steps.last { $0 < scale } ?? steps.first! }
}

/// A size or distance at the current zoom.
@MainActor func z(_ size: CGFloat) -> CGFloat { size * Zoom.shared.scale }

extension Font {
    /// One of Apple's text styles at the current zoom.
    @MainActor static func z(_ style: TextStyle) -> Font {
        if Zoom.shared.scale == 1 { return .system(style) }
        let size = NSFont.preferredFont(forTextStyle: style.appKit).pointSize * Zoom.shared.scale
        return .system(size: size, weight: style == .headline ? .bold : .regular)
    }
}

private extension Font.TextStyle {
    var appKit: NSFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

struct ZoomMenuItems: View {
    var body: some View {
        let zoom = Zoom.shared
        Button("Actual Size", systemImage: "1.magnifyingglass") { zoom.chosen = 1 }
            .keyboardShortcut("0").disabled(zoom.chosen == 1)
        Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom.chosen = Zoom.larger(than: zoom.scale) }
            .keyboardShortcut("+").disabled(!zoom.canGrow)
        Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom.chosen = Zoom.smaller(than: zoom.scale) }
            .keyboardShortcut("-").disabled(zoom.scale <= 1)
    }
}
