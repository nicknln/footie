import SwiftUI

struct MenuBarPanel: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let live = store.shownLiveMatches
        let shown = live.isEmpty ? store.todaysMatches.filter { store.isYours($0) } : live

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(live.isEmpty ? "Your teams today" : "Live now").font(.headline)
                Spacer()
                if store.isSample { Text("Sample data").font(.caption).foregroundStyle(Palette.secondaryText) }
            }
            .padding(12)

            if shown.isEmpty {
                Text("Your teams aren't playing today, and nothing is live.")
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
            } else if shown.count > 7 {
                ScrollView { rows(shown) }.frame(height: 400)
            } else {
                rows(shown)
            }

            Divider()
            HStack {
                Button("Open Football Scores") { open() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(12)
        }
        .frame(width: 310)
        .onAppear { store.checkIfStale() }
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
