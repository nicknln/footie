import SwiftUI

/// Every team in the app's leagues, with a star to follow or unfollow each one.
struct TeamPicker: View {
    @Environment(ScoreStore.self) private var store
    @State private var search = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Search teams", text: $search).textFieldStyle(.roundedBorder).focused($isSearching).padding(12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(League.allCases) { league in
                        let teams = teams(in: league)
                        if !teams.isEmpty {
                            Text(league.name).font(.callout).foregroundStyle(Palette.secondaryText)
                                .padding(EdgeInsets(top: 12, leading: 12, bottom: 4, trailing: 12))
                                .accessibilityAddTraits(.isHeader)
                            ForEach(teams) { row($0) }
                        }
                    }
                    if League.allCases.allSatisfy({ teams(in: $0).isEmpty }) {
                        Text("No teams found.").foregroundStyle(Palette.secondaryText).padding(12)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .frame(width: 280, height: 420)
        .onAppear { isSearching = true }
    }

    /// Clubs in the Champions League are listed under their own league where the app has it.
    private func teams(in league: League) -> [Team] {
        (store.tables[league] ?? []).map(\.team)
            .filter { store.mainLeague(of: $0.id) == league && (search.isEmpty || $0.name.localizedStandardContains(search)) }
            .sorted { $0.shortName < $1.shortName }
    }

    private func row(_ team: Team) -> some View {
        FollowButton(team: team, star: .trailing) { isFollowing in
            HStack(spacing: 10) {
                Crest(team: team, size: 20)
                Text(team.shortName).lineLimit(1)
                Spacer(minLength: 0)
                FollowStar(isFollowing: isFollowing)
            }
            .padding(.horizontal, 12).frame(height: 32).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(HoverRow(inset: 0))
        .accessibilityInputLabels([team.shortName, team.name])
        .accessibilityLabel(store.isFollowing(team) ? "Unfollow \(team.name)" : "Follow \(team.name)")
    }
}

/// A star beside a followed team's name, and nothing beside any other. A view of its own, so that
/// following a team doesn't redraw the whole table it's in.
struct YourStar: View {
    @Environment(ScoreStore.self) private var store
    let team: Team

    var body: some View {
        if store.isFollowing(team) { Image(systemName: "star.fill") }
    }
}

/// Yellow and filled for a followed team, an outline for any other.
struct FollowStar: View {
    @Environment(\.backgroundProminence) private var prominence
    let isFollowing: Bool

    /// White on a selected row, like the row's text, because gold turns muddy on the highlight.
    private var style: AnyShapeStyle {
        if prominence == .increased { return AnyShapeStyle(.white) }
        return AnyShapeStyle(isFollowing ? Palette.star : Palette.secondaryText)
    }

    var body: some View {
        Image(systemName: isFollowing ? "star.fill" : "star")
            .foregroundStyle(style)
    }
}
