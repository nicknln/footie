import SwiftUI

/// Says which side a team is on: a tag for a team you follow and, in an opened match, plain words for the other.
/// Hidden from VoiceOver, which reads the match as a sentence that says who is at home.
struct SideLabel: View {
    @Environment(ScoreStore.self) private var store
    let team: Team
    let match: Match
    var showsBoth = false

    var body: some View {
        if !match.isNeutral {
            let isHome = team.id == match.home.id
            if store.isFollowing(team) {
                HStack(spacing: z(3)) {
                    Image(systemName: isHome ? "house.fill" : "airplane")
                    Text(isHome ? "Home" : "Away")
                }
                .font(.z(.caption2)).fontWeight(.semibold).foregroundStyle(.white).lineLimit(1).fixedSize()
                .padding(.horizontal, z(6)).padding(.vertical, z(1))
                // Darker than the club's colour, so the white text stays easy to read.
                .background(.black.opacity(0.28), in: .capsule)
                .accessibilityHidden(true)
            } else if showsBoth {
                Text(isHome ? "Home" : "Away").font(.z(.caption)).lineLimit(1).fixedSize().accessibilityHidden(true)
            }
        }
    }
}
