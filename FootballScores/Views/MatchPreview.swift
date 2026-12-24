import SwiftUI

/// A followed team's next match, comparing the two sides.
struct MatchPreview: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    var showsTeamLinks = true
    private static let labelWidth: CGFloat = 120

    var body: some View {
        let followed = [match.home, match.away].filter(store.isFollowing)
        VStack(spacing: z(10)) {
            // A team's own page is already headed in its colours.
            if showsTeamLinks { MatchBanner(match: match, note: match.venue).padding([.horizontal, .top], z(-16)).padding(.bottom, z(4)) } else {
            HStack(spacing: z(10)) {
                name(match.home, alignment: .trailing)
                Crest(team: match.home, size: z(40))
                VStack(spacing: 0) {
                    Text(match.statusText).font(.z(.title2)).fontWeight(.semibold).monospacedDigit()
                    if let venue = match.venue {
                        Text(venue).font(.z(.caption)).foregroundStyle(Palette.secondaryText).lineLimit(1)
                    }
                }
                .frame(width: z(Self.labelWidth))
                Crest(team: match.away, size: z(40))
                name(match.away, alignment: .leading)
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel([store.spoken(match), match.venue].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isHeader)
            Divider()
            }
            MatchComparison(match: match, labelWidth: Self.labelWidth)
            ForEach(followed) { team in
                if let rank = store.rankAfterWin(of: team.id, in: match.league) {
                    Label("A win could lift \(team.shortName) to \(rank.ordinal)", systemImage: "arrow.up")
                        .fontWeight(.medium)
                }
            }
            if showsTeamLinks {
                Divider()
                HStack(spacing: z(16)) { ForEach(followed) { TeamLink(team: $0) } }
            }
        }
        .padding(z(16))
        .background(Palette.card, in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
    }

    private func name(_ team: Team, alignment: Alignment) -> some View {
        HStack(spacing: z(5)) {
            if store.isFollowing(team) {
                Image(systemName: "star.fill").font(.z(.caption2)).foregroundStyle(Palette.star).accessibilityLabel("Following")
            }
            Text(team.shortName).font(.z(.title3)).fontWeight(.semibold).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }
}

/// The two sides' league positions, points and recent results.
struct MatchComparison: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    let labelWidth: CGFloat
    /// Needed where the teams aren't already shown above.
    var showsCrests = false

    var body: some View {
        // In a narrow pane the labels give way, so the results are never cut off.
        ViewThatFits(in: .horizontal) {
            rows(labelWidth: labelWidth)
            rows(labelWidth: min(labelWidth, 58))
        }
    }

    private func rows(labelWidth: CGFloat) -> some View {
        VStack(spacing: z(10)) {
            if showsCrests {
                compare("v", nil, labelWidth) { crest(match.home) } _: { crest(match.away) }
            }
            if let home = store.standing(of: match.home.id, in: match.league),
               let away = store.standing(of: match.away.id, in: match.league) {
                compare("Position", (home.rank.ordinal, away.rank.ordinal), labelWidth) { Text(home.rank.ordinal) } _: { Text(away.rank.ordinal) }
                compare("Points", ("\(home.points)", "\(away.points)"), labelWidth) { Text("\(home.points)") } _: { Text("\(away.points)") }
            }
            compare("Last five", (store.spokenForm(of: match.home.id), store.spokenForm(of: match.away.id)), labelWidth) { FormBadges(teamID: match.home.id) } _: { FormBadges(teamID: match.away.id) }
        }
    }

    private func crest(_ team: Team) -> some View {
        Crest(team: team, size: z(24)).help(team.name)
    }

    private func compare(_ label: String, _ spoken: (home: String, away: String)?, _ labelWidth: CGFloat, @ViewBuilder _ home: () -> some View,
                         @ViewBuilder _ away: () -> some View) -> some View {
        HStack {
            home().frame(maxWidth: .infinity, alignment: .trailing)
            Text(label).foregroundStyle(Palette.secondaryText).frame(width: z(labelWidth))
            away().frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spoken.map { "\(label): \(match.home.name) \($0.home), \(match.away.name) \($0.away)" } ?? "")
        .accessibilityHidden(spoken == nil)
    }
}

/// Opens a team's page.
struct TeamLink: View {
    @Environment(ScoreStore.self) private var store
    let team: Team

    var body: some View {
        Button { store.open(team) } label: {
            HStack(spacing: z(4)) {
                Text("\(team.shortName) team page")
                Image(systemName: "chevron.right").font(.z(.caption)).accessibilityHidden(true)
            }
            .frame(minHeight: z(22))
            .contentShape(.rect)
        }
        .buttonStyle(.readableLink)
    }
}

/// The last five results, oldest first.
struct FormBadges: View {
    @Environment(ScoreStore.self) private var store
    let teamID: Team.ID
    /// Leaves out other competitions, or nil to count them all.
    var league: League?

    var body: some View {
        let results = store.results(of: teamID).filter { league == nil || $0.league == league }.suffix(5)
        if results.isEmpty {
            Text("–").foregroundStyle(Palette.secondaryText).accessibilityLabel("No recent results")
        } else {
            // Drawn as one picture: as separate views, a table's badges are most of the work of showing it.
            let shown = results.map { store.hides($0) ? nil : $0.result(for: teamID) }
            Canvas { context, _ in
                for (index, result) in shown.enumerated() {
                    let box = CGRect(x: CGFloat(index) * z(24), y: 0, width: z(20), height: z(20))
                    context.fill(Path(roundedRect: box, cornerRadius: z(5)), with: .color(result?.color ?? MatchResult.draw.color))
                    context.draw(Text(result?.rawValue ?? "?").font(.z(.caption)).fontWeight(.semibold).foregroundStyle(.white),
                                 at: CGPoint(x: box.midX, y: box.midY))
                }
            }
            .frame(width: z(CGFloat(shown.count * 24 - 4)), height: z(20))
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(store.spokenForm(of: teamID, in: league))
        }
    }
}

extension ScoreStore {
    /// The match in words, with any teams the user follows.
    func spoken(_ match: Match) -> String {
        let followed = [match.home, match.away].filter(isFollowing).map(\.shortName)
        return (hides(match) ? match.spokenWithoutScore : match.spoken) + (followed.isEmpty ? "" : ", following \(followed.joined(separator: " and "))")
    }

    /// The last five results, oldest first.
    func spokenForm(of teamID: Team.ID, in league: League? = nil) -> String {
        let shown = results(of: teamID).filter { league == nil || $0.league == league }.suffix(5)
        return shown.isEmpty ? "no recent results" : shown.map { hides($0) ? "hidden" : $0.result(for: teamID).word.lowercased() }.joined(separator: ", ")
    }
}

extension MatchResult {
    var color: Color {
        switch self {
        case .win: Color(red: 0.13, green: 0.5, blue: 0.26)
        case .draw: Color(white: 0.4)
        case .loss: Color(red: 0.77, green: 0.2, blue: 0.22)
        }
    }
    var word: String {
        switch self {
        case .win: "Win"
        case .draw: "Draw"
        case .loss: "Loss"
        }
    }
}

struct ResultBadge: View {
    let result: MatchResult

    var body: some View {
        Text(result.rawValue)
            .font(.z(.caption)).fontWeight(.semibold).foregroundStyle(.white)
            .frame(width: z(20), height: z(20))
            .background(result.color, in: .rect(cornerRadius: 5))
            .accessibilityLabel(result.word)
    }
}

extension Int {
    /// "1st", "2nd", "3rd"…
    @MainActor var ordinal: String { Self.ordinalFormatter.string(from: self as NSNumber) ?? "\(self)" }

    /// Kept, because making a formatter is slow.
    @MainActor private static let ordinalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter
    }()
}
