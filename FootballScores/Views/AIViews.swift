import SwiftUI

/// Says which words came from Apple's AI.
struct AILabel: View {
    let title: String
    var isAI = true

    var body: some View {
        Label(title, systemImage: isAI ? "apple.intelligence" : "text.alignleft")
            .font(.z(.caption)).fontWeight(.semibold).foregroundStyle(Palette.secondaryText)
            .help(isAI ? "Written by Apple's AI on this Mac" : "Written by the app")
    }
}

/// A text that appears once it has been written.
private struct WrittenText: View {
    let text: AppleAI.Text?
    var body: some View {
        if let text {
            Text(text.words).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        } else {
            HStack(spacing: z(6)) { ProgressView().controlSize(.mini); Text("Writing…").foregroundStyle(Palette.secondaryText) }
        }
    }
}

// MARK: Recap

struct Recap: View {
    let match: Match
    /// Includes the score and events, so a correction in the feed gets a new recap.
    private var key: String { "recap-\(match.id)-\(match.homeScore)-\(match.awayScore)-\(match.events.count)" }

    var body: some View {
        let text = AppleAI.shared.texts[key]
        VStack(alignment: .leading, spacing: z(4)) {
            AILabel(title: "Recap", isAI: text?.isAI ?? true)
            WrittenText(text: text).font(.z(.body))
        }
        .frame(maxWidth: z(440), alignment: .leading)
        .padding(.vertical, z(6))
        .task(id: key) { await AppleAI.shared.write(key, match.recapBrief) }
    }
}

// MARK: Should I watch it?

struct WatchVerdict: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    @State private var isReady = false

    var body: some View {
        VStack(spacing: z(6)) {
            if isReady {
                let text = AppleAI.shared.texts["watch-\(match.id)"]
                Text(match.watchability(store.details[match.id]).verdict.rawValue).font(.z(.headline))
                WrittenText(text: text).multilineTextAlignment(.center)
                AILabel(title: "No spoilers", isAI: text?.isAI ?? true)
            } else {
                ProgressView().controlSize(.small)
            }
            Button("Show Score") { store.showScore(of: match) }.controlSize(.small).padding(.top, z(4))
        }
        .frame(maxWidth: z(400))
        .padding(.top, z(4)).padding(.bottom, z(12))
        .task {
            if store.details[match.id] == nil { await store.loadDetail(of: match) }
            isReady = true
            await AppleAI.shared.write("watch-\(match.id)", match.watchBrief(store.details[match.id]))
        }
    }
}
