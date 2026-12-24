import SwiftUI

/// One team's current or next match, results, fixtures and league table.
struct TeamPage: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = TeamSection.overview
    @State private var width: CGFloat = 1000
    private var isNarrow: Bool { width < z(720) }
    /// The match opened on this page. Kept apart from the timeline's own open matches.
    @State private var openMatch: Match.ID?
    let team: Team

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ClubHero(team: team, isNarrow: isNarrow)
                VStack(alignment: .leading, spacing: z(22)) { content }
                    .padding(z(24))
                    .padding(.bottom, z(56)) // Clear of the floating controls.
                    .frame(maxWidth: z(980))
                    .frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .bottom) { TeamControls(team: team, selection: $shown).padding(.bottom, z(18)) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder private var content: some View {
        let live = store.liveMatch(of: team.id)
        let fixtures = store.fixtures(of: team.id)
        switch shown {
        case .overview:
            if let live {
                section("Live now") { TimelineRow(match: live, opensInPlace: true).padding(.horizontal, z(-8)) }
            } else if let next = fixtures.first {
                section("Next match, \(Self.day(next.kickoff))") { MatchPreview(match: next, showsTeamLinks: false) }
            }
            if let league = store.mainLeague(of: team.id), league != .championsLeague {
                VStack(alignment: .leading, spacing: z(8)) {
                    tableHeader("The season so far")
                    SeasonCard(team: team, league: league)
                }
            } else {
                nearbyTable
            }
            let columns = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: z(22)))
                : AnyLayout(HStackLayout(alignment: .top, spacing: z(28)))
            columns {
                matchList("Recent results", store.results(of: team.id).suffix(5).reversed(), empty: "No results yet.")
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .accessibilityElement(children: .contain)
                matchList("Coming up", fixtures.dropFirst(live == nil ? 1 : 0).prefix(5), empty: "No more fixtures listed yet.")
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .accessibilityElement(children: .contain)
            }
        case .results:
            matchList("Results", store.results(of: team.id).reversed(), empty: "No results yet.")
        case .fixtures:
            matchList("Fixtures", fixtures[...], empty: "No fixtures listed yet.")
        case .table:
            fullTable
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: z(8)) {
            Text(title).font(.z(.headline)).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func matchList(_ title: String, _ matches: some Collection<Match>, empty: String) -> some View {
        section(title) {
            VStack(spacing: 0) {
                ForEach(Array(matches)) { match in
                    let isOpen = openMatch == match.id
                    VStack(spacing: 0) {
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { openMatch = isOpen ? nil : match.id }
                        } label: {
                            matchLine(match).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(match.kickoff.formatted(.dateTime.day().month(.wide))), \(store.hides(match) ? match.spokenWithoutScore : match.spoken)")
                        .accessibilityHint(isOpen ? "Hides details" : "Shows details")
                        if isOpen {
                            if store.hides(match) { WatchVerdict(match: match) } else { details(match) }
                        }
                    }
                    .clipped()
                    .modifier(HoverRow(isHighlighted: isOpen))
                }
                if matches.isEmpty {
                    Text(empty).foregroundStyle(Palette.secondaryText).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, z(16)).padding(.vertical, z(8))
            .background(Palette.card, in: .rect(cornerRadius: 12))
        }
    }

    private func matchLine(_ match: Match) -> some View {
        let opponent = match.opponent(of: team.id)
        return HStack(spacing: z(8)) {
            Text(match.kickoff.formatted(.dateTime.day().month(.abbreviated)))
                .foregroundStyle(Palette.secondaryText).frame(width: z(50), alignment: .leading)
            Crest(team: opponent, size: z(20))
            Text("\(opponent.shortName) (\(match.home.id == team.id ? "home" : "away"))").lineLimit(1)
            Spacer(minLength: 4)
            if store.hides(match) {
                HiddenScore()
            } else if match.isFinished {
                let score = match.score(for: team.id)
                Text("\(score.own)–\(score.other)").font(.score(16)).monospacedDigit().fixedSize()
                ResultBadge(result: match.result(for: team.id))
            } else {
                Text(match.statusText).monospacedDigit().foregroundStyle(Palette.secondaryText).fixedSize()
            }
        }
        .frame(height: z(32))
        .accessibilityElement(children: .combine)
    }

    /// Goals and cards, or how the sides compare before kick-off.
    private func details(_ match: Match) -> some View {
        VStack(spacing: z(8)) {
            if match.isFinished { Recap(match: match) }
            if let shootout = match.shootout { Text(shootout) }
            if match.phase == .scheduled {
                MatchComparison(match: match, labelWidth: 58, showsCrests: true)
            } else if match.events.isEmpty {
                Text("No goals or cards.").foregroundStyle(Palette.secondaryText)
            }
            ForEach(match.events) { event in
                let line = EventLine(match: match, event: event, gap: 0)
                HStack(spacing: z(8)) {
                    line.icon
                    Text(event.player ?? line.title).lineLimit(1)
                    Text(line.detail).foregroundStyle(Palette.secondaryText).fixedSize()
                    Spacer(minLength: 4)
                    Text(match.team(of: event).shortName)
                        .foregroundStyle(Palette.secondaryText).lineLimit(1)
                }
                .accessibilityElement()
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(match.spoken(event))
            }
            if let venue = match.venue { Text(venue).foregroundStyle(Palette.secondaryText) }
            TeamLink(team: match.opponent(of: team.id))
        }
        .font(.z(.callout))
        .padding(.top, z(4))
        .padding(.bottom, z(12))
    }

    // MARK: Table

    private func tableHeader(_ title: String) -> some View {
        HStack {
            Text(title).font(.z(.headline)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { shown = .table } label: { Text("Full Table").frame(minHeight: z(22)).contentShape(.rect) }
            .buttonStyle(.readableLink)
        }
    }

    /// For clubs only followed in the Champions League, which have no season section to show where they stand.
    @ViewBuilder private var nearbyTable: some View {
        if let league = store.mainLeague(of: team.id), let standings = store.tables[league],
           let index = standings.firstIndex(where: { $0.id == team.id }) {
            let first = max(0, min(index - 3, standings.count - 7))
            VStack(alignment: .leading, spacing: 0) {
                tableHeader(league.name)
                rows(standings[first..<min(first + 7, standings.count)], in: league)
                    .padding(z(12)).background(Palette.card, in: .rect(cornerRadius: 12)).padding(.top, z(8))
            }
        } else {
            Text("The league table isn't available right now.").foregroundStyle(Palette.secondaryText)
        }
    }

    @ViewBuilder private var fullTable: some View {
        if let league = store.mainLeague(of: team.id), let standings = store.tables[league] {
            section(league.name) { rows(standings[...], in: league).padding(z(12)).background(Palette.card, in: .rect(cornerRadius: 12)) }
        } else {
            Text("The league table isn't available right now.").foregroundStyle(Palette.secondaryText)
        }
    }

    private func rows(_ shown: ArraySlice<Standing>, in league: League) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            tableLine(played: "P", difference: "GD", points: "Pts") { Spacer(minLength: 0) }
                .font(.z(.caption)).foregroundStyle(Palette.secondaryText)
                .accessibilityHidden(true)
            ForEach(shown) { standing in
                if standing.id == team.id {
                    tableLine(standing).accessibilityAddTraits(.isSelected).background(.quaternary, in: .rect(cornerRadius: 6))
                } else {
                    Button { store.open(standing.team) } label: { tableLine(standing).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the team's page")
                        .modifier(HoverRow(inset: 0))
                }
                if standing.rank == league.lastSafeRank { RelegationLine() }
            }
        }
    }

    private func tableLine(_ standing: Standing) -> some View {
        tableLine(played: "\(standing.played)",
                  difference: standing.goalDifference.formatted(.number.sign(strategy: .always(includingZero: false))),
                  points: "\(standing.points)") {
            Text("\(standing.rank)").foregroundStyle(Palette.secondaryText).frame(width: z(20), alignment: .trailing)
            Crest(team: standing.team, size: z(20))
            Text(standing.team.shortName).lineLimit(1)
            Spacer(minLength: 0)
        }
        .fontWeight(standing.id == team.id ? .semibold : .regular)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.mainLeague(of: team.id).map { standing.spoken(in: $0) } ?? standing.team.name)
    }

    private func tableLine(played: String, difference: String, points: String,
                           @ViewBuilder _ leading: () -> some View) -> some View {
        HStack(spacing: z(8)) {
            leading()
            Text(played).frame(width: z(22), alignment: .trailing)
            Text(difference).frame(width: z(32), alignment: .trailing)
            Text(points).frame(width: z(26), alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, z(8))
        .frame(height: z(30))
    }
}
