import SwiftUI

struct MenuBarPanel: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let live = store.shownLiveMatches
        let shown = live.isEmpty ? store.todaysMatches.filter { store.isYours($0) } : live
        let results = store.menuBarResults.filter { !shown.contains($0) }

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(!live.isEmpty ? "Live now" : shown.isEmpty && !results.isEmpty ? "Full time" : "Your teams today").font(.headline)
                Spacer()
                if store.isSample { Text("Sample data").font(.caption).foregroundStyle(Palette.secondaryText) }
            }
            .padding(12)

            if shown.isEmpty && results.isEmpty {
                Text("Your teams aren't playing today, and nothing is live.")
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
            } else if shown.count + results.count > 6 {
                ScrollView { sections(shown, results) }.frame(height: 400)
            } else {
                sections(shown, results)
            }

            Divider()
            HStack {
                Button("Open Football Scores") { open() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(FooterButtonStyle())
            // With each button's own space, the text still lines up with the rest of the panel.
            .padding(.horizontal, 4).padding(.vertical, 7)
        }
        .frame(width: 310)
        .onAppear { store.checkIfStale() }
    }

    private func sections(_ shown: [Match], _ results: [Match]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !shown.isEmpty { rows(shown) }
            if !results.isEmpty {
                if !shown.isEmpty { Text("Full time").font(.headline).padding(.horizontal, 12).padding(.vertical, 6) }
                rows(results)
            }
        }
    }

    private func rows(_ matches: [Match]) -> some View {
        VStack(spacing: 0) {
            ForEach(matches) { match in
                Button {
                    store.reveal(matchID: match.id)
                    open()
                } label: {
                    MatchRow(match: match).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this match in Football Scores")
                .modifier(HoverRow())
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
            }
        }
        .padding(.bottom, 8)
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate()
        dismiss()
    }
}

/// Lights up under the pointer, and a little more when pressed.
private struct FooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        @State private var isHovering = false
        let configuration: Configuration

        var body: some View {
            let isLit = isHovering || configuration.isPressed
            configuration.label
                .foregroundStyle(isLit ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondaryText))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.primary.opacity(configuration.isPressed ? 0.16 : isHovering ? 0.08 : 0), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }
    }
}
