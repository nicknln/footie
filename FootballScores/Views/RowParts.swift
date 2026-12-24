import AppKit
import SwiftUI

/// A row that highlights under the pointer, to show it can be clicked.
struct HoverRow: ViewModifier {
    @State private var isHovering = false
    var isHighlighted = false
    var inset: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, inset)
            .background(isHovering || isHighlighted ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
            .padding(.horizontal, -inset)
            .onHover { isHovering = $0 }
    }
}

/// Drawn below the last safe place in a league table.
struct RelegationLine: View {
    var body: some View {
        HStack(spacing: z(8)) {
            Rectangle().fill(Palette.relegation.opacity(0.7)).frame(height: z(1))
            Text("Relegation").font(.z(.caption)).foregroundStyle(Palette.relegation).fixedSize()
        }
        .padding(.horizontal, z(8))
        // Each team below it says so itself.
        .accessibilityHidden(true)
    }
}

/// A yellow or red card, with an edge so that yellow shows up on white.
struct CardIcon: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2).fill(color)
            .strokeBorder(.primary.opacity(0.45), lineWidth: 1)
            .frame(width: z(10), height: z(13))
    }
}

/// Text that opens something. Brighter than the system's link colour in dark mode, which is hard to read on cards.
struct ReadableLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.link)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .pointerStyle(.link)
    }
}

extension ButtonStyle where Self == ReadableLinkStyle {
    static var readableLink: ReadableLinkStyle { ReadableLinkStyle() }
}
