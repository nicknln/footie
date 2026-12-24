import SwiftUI

/// Shown once after an update, and from the Help menu.
struct WhatsNewSheet: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                Text("What's New in Football Scores").font(.title).fontWeight(.bold).accessibilityAddTraits(.isHeader)
            }
            .padding(.top, 28).padding(.bottom, 22)
            // Scrolls only when several versions are listed together.
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
            Button { store.finishNews() } label: { Text("Continue").frame(minWidth: 120) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                .padding(.vertical, 24)
        }
        .frame(width: 480).frame(maxHeight: 620)
        .background(Palette.window)
        .onExitCommand { store.finishNews() }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(store.news) { release in
                Text("Version \(release.version)").font(.headline).foregroundStyle(Palette.secondaryText).accessibilityAddTraits(.isHeader)
                ForEach(release.changes, id: \.title) { change in
                    HStack(alignment: .top, spacing: 16) {
                        Image(systemName: change.symbol).font(.title2).foregroundStyle(Palette.link).frame(width: 32).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(change.title).font(.headline)
                            Text(change.text).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 44)
    }
}
