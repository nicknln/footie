import SwiftUI

/// A compact two-line match, used in the menu bar panel.
struct MatchRow: View {
    @Environment(ScoreStore.self) private var store
    let match: Match

    var body: some View {
        HStack(spacing: 10) {
            StatusLabel(match: match).font(.callout).frame(width: 66, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                line(match.home, match.homeScore)
                line(match.away, match.awayScore)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement()
        .accessibilityLabel(store.spoken(match))
    }

    private func line(_ team: Team, _ score: Int) -> some View {
        HStack(spacing: 8) {
            Crest(team: team, size: 24)
            Text(team.shortName).lineLimit(1)
            if store.isFollowing(team) {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(Palette.secondaryText)
                    .accessibilityLabel("Following")
            }
            Spacer()
            if store.hides(match) { HiddenScore() } else if match.hasScore { Text("\(score)").monospacedDigit().fontWeight(.semibold) }
        }
    }
}

/// Stands in for a score that is hidden.
struct HiddenScore: View {
    var body: some View {
        Image(systemName: "eye.slash").foregroundStyle(Palette.secondaryText).accessibilityLabel("Score hidden")
    }
}

struct StatusLabel: View {
    @Environment(\.backgroundProminence) private var prominence
    let match: Match

    /// Green marks a live match, except on a selected row where it would be unreadable.
    private var style: AnyShapeStyle {
        if prominence == .increased { return AnyShapeStyle(.primary) }
        return match.isLive ? AnyShapeStyle(.live) : AnyShapeStyle(Palette.secondaryText)
    }

    var body: some View {
        Text(match.statusText)
            .monospacedDigit()
            .lineLimit(1)
            .fontWeight(match.isLive ? .semibold : .regular)
            .foregroundStyle(style)
            .accessibilityLabel(match.isLive ? "Live, \(match.statusText)" : match.statusText)
    }
}
