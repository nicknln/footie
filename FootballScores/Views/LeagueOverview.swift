import SwiftUI

private struct Card: ViewModifier {
    var padding: CGFloat = z(16)
    func body(content: Content) -> some View {
        content.padding(padding).background(Palette.card, in: .rect(cornerRadius: 12))
            // Read one card at a time, not across cards that sit side by side.
            .accessibilityElement(children: .contain)
    }
}

/// One league's matches, table and leading players on a single page.
struct LeagueOverview: View {
    private enum Tab: String, CaseIterable { case overview = "Overview", table = "Table", players = "Top Players" }
    @Environment(ScoreStore.self) private var store
    @State private var tab = Tab.overview
    /// Tabs opened so far, which stay loaded like the pages do.
    @State private var visited: Set<Tab> = []
    @State private var chosen: Match.ID?
    @State private var isLoadingDetail = true
    let league: League

    var body: some View {
        let matches = store.matches(in: league)
        let match = matches.first { $0.id == chosen } ?? standout(matches)
        VStack(spacing: z(12)) {
            header
            ZStack {
                ForEach(Tab.allCases.filter { visited.contains($0) || $0 == tab }, id: \.self) { item in
                    KeptPage(isShown: item == tab) {
                        switch item {
                        case .overview: overview(matches, match)
                        case .table: TableCard(league: league, isFull: true) {}
                        case .players: LeadersCard(league: league, limit: 20)
                        }
                    }
                }
            }
        }
        .onChange(of: tab, initial: true) { visited.insert(tab) }
        .modifier(DetailLoader(match: match, league: league, isLoading: $isLoadingDetail))
    }

    /// A followed team's live match, then any live match, then the latest result.
    private func standout(_ matches: [Match]) -> Match? {
        let live = matches.filter(\.isLive)
        return live.first(where: store.isYours) ?? live.first ?? matches.last(where: \.isFinished) ?? matches.first
    }

    private func overview(_ matches: [Match], _ match: Match?) -> some View {
        let matchesCard = MatchesCard(matches: matches, selected: match?.id) { chosen = $0 }.frame(width: z(330))
        let matchCard = Group {
            if let match {
                MatchCard(match: match, isLoading: isLoadingDetail)
            } else {
                Text("No matches to show.").foregroundStyle(Palette.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).modifier(Card())
            }
        }
        let table = TableCard(league: league, isFull: false) { tab = .table }
        return GeometryReader { geometry in
            if geometry.size.width >= z(1064), geometry.size.height >= z(660) {
                VStack(spacing: z(12)) {
                    HStack(spacing: z(12)) {
                        matchesCard
                        matchCard
                        table.frame(width: z(430))
                    }
                    HStack(spacing: z(12)) {
                        LeadersCard(league: league, limit: 5)
                        YourTeamsCard().frame(width: z(430))
                    }
                    .frame(height: z(268))
                }
            } else {
                // Too small to show everything at once.
                ScrollView {
                    VStack(spacing: z(12)) {
                        HStack(spacing: z(12)) { matchesCard; matchCard }.frame(height: z(500))
                        table.frame(height: z(440))
                        LeadersCard(league: league, limit: 5).frame(height: z(268))
                        YourTeamsCard().frame(height: z(230))
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
            }
        }
    }

    private var header: some View {
        Picker("View", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .frame(maxWidth: .infinity)
    }
}

/// Keeps the chosen match's statistics up to date while its page is showing.
private struct DetailLoader: ViewModifier {
    // Reading the page here, not in the overview, avoids redrawing its cards on every switch.
    @Environment(ScoreStore.self) private var store
    let match: Match?
    let league: League
    @Binding var isLoading: Bool

    func body(content: Content) -> some View {
        let isShown = store.page == .league(league) && store.openTeam == nil
        // Starts again at kick-off and at full time.
        content.task(id: [match?.id, match?.isLive.description, isShown.description]) {
            guard isShown, let match, match.hasScore else { return }
            isLoading = store.details[match.id] == nil
            while !store.hasFinalDetail(of: match) {
                await store.loadDetail(of: match)
                if Task.isCancelled { return }
                isLoading = false
                // Waits for new numbers during a match, or to try again after a failure.
                if store.hasFinalDetail(of: match) { return }
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { return }
            }
        }
    }
}

private struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.z(.headline)).accessibilityAddTraits(.isHeader) }
}

private struct MatchesCard: View {
    @Environment(ScoreStore.self) private var store
    enum Filter: String, CaseIterable { case all = "All", live = "Live", results = "Results", upcoming = "Next" }
    @State private var filter = Filter.all
    let matches: [Match]
    let selected: Match.ID?
    let select: (Match.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: z(10)) {
            CardTitle("Matches")
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: z(2)) {
                    let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.kickoff) }
                    ForEach(days.keys.sorted(by: filter == .results ? (>) : (<)), id: \.self) { day in
                        Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.z(.callout))
                            .foregroundStyle(Palette.secondaryText).padding(.top, z(8)).padding(.bottom, z(2))
                            .accessibilityAddTraits(.isHeader)
                        ForEach(days[day] ?? []) { row($0) }
                    }
                    if shown.isEmpty { Text(filter == .live ? "No live matches right now." : "No matches to show.").foregroundStyle(Palette.secondaryText).padding(.top, z(8)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { store.show(.timeline) } label: { MoreLabel("Open Timeline") }.controlSize(.large)
        }
        .frame(maxHeight: .infinity)
        .modifier(Card())
    }

    private var shown: [Match] {
        let done = matches.filter(\.isFinished), live = matches.filter(\.isLive)
        let next = matches.filter { !$0.hasScore && $0.kickoff > .now.addingTimeInterval(-3 * 3600) }
        return switch filter {
        case .all: Array(done.suffix(4)) + live + next.prefix(8)
        case .live: live
        case .results: Array(done.suffix(20))
        case .upcoming: Array(next.prefix(20))
        }
    }

    private func row(_ match: Match) -> some View {
        Button { select(match.id) } label: {
            HStack(spacing: z(7)) {
                Text(match.home.shortName).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .trailing)
                Crest(team: match.home, size: z(20))
                VStack(spacing: 0) {
                    if store.hides(match) {
                        HiddenScore()
                    } else {
                        Text(match.hasScore ? "\(match.homeScore)–\(match.awayScore)" : match.statusText)
                            .font(match.hasScore ? .score(17) : .z(.body)).fontWeight(match.hasScore ? .semibold : .regular).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    if match.isLive { StatusLabel(match: match).font(.z(.caption)) }
                }
                .frame(width: z(42))
                Crest(team: match.away, size: z(20))
                Text(match.away.shortName).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, z(6)).frame(height: z(32))
            .background(match.id == selected ? Palette.selected : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(HoverRow(inset: 0))
        .accessibilityLabel(store.spoken(match))
        .accessibilityInputLabels([match.home.shortName, match.away.shortName])
        .accessibilityHint("Shows this match beside the list")
        .accessibilityAddTraits(match.id == selected ? .isSelected : [])
    }
}

private struct MoreLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).frame(maxWidth: .infinity) }
}

private struct MatchCard: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    let isLoading: Bool

    var body: some View {
        let detail = store.details[match.id]
        VStack(spacing: z(12)) {
            MatchBanner(match: match, opensTeams: true).padding([.horizontal, .top], z(-16))
            if !store.hides(match) {
                if let shootout = match.shootout { Text(shootout) }
                let goals = match.events.filter { [.goal, .penalty, .ownGoal, .redCard].contains($0.kind) }
                if !goals.isEmpty {
                    HStack(alignment: .top, spacing: z(24)) {
                        events(goals.filter { $0.teamID == match.home.id }, alignment: .trailing)
                        events(goals.filter { $0.teamID == match.away.id }, alignment: .leading)
                    }
                }
            }
            Text(facts(detail)).font(.z(.callout)).foregroundStyle(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.8)
            Divider()
            if store.hides(match) {
                WatchVerdict(match: match)
            } else if match.phase == .scheduled {
                CardTitle("How they compare")
                MatchComparison(match: match, labelWidth: 90)
            } else if let stats = detail?.stats, !stats.isEmpty {
                ScrollView {
                    VStack(spacing: 0) { ForEach(stats) { StatLine(stat: $0, match: match) } }
                }
            } else if isLoading, match.hasScore {
                ProgressView("Loading match stats…").controlSize(.small)
            } else {
                Text("Match stats aren't available.").foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(Card()).clipShape(.rect(cornerRadius: 12))
        .celebrates(match)
    }

    private func facts(_ detail: MatchDetail?) -> String {
        let place = [match.venue, detail?.city].compactMap { $0 }.joined(separator: ", ")
        let crowd = detail?.attendance.flatMap { $0 > 0 ? "\($0.formatted()) fans" : nil }
        return [match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), place, crowd]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private func events(_ events: [MatchEvent], alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: z(4)) {
            ForEach(events) { event in
                let line = EventLine(match: match, event: event, gap: 0)
                HStack(spacing: z(5)) {
                    if alignment == .leading { line.icon }
                    Text(event.player ?? line.title).lineLimit(1)
                    Text(line.detail).foregroundStyle(Palette.secondaryText).fixedSize()
                    if alignment == .trailing { line.icon }
                }
                .font(.z(.callout))
                .accessibilityElement()
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(match.spoken(event))
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }
}

/// One statistic. The larger figure stands out in its club's colour.
private struct StatLine: View {
    let stat: MatchDetail.Stat
    let match: Match

    var body: some View {
        // More fouls or cards is nothing to highlight.
        let share = stat.label.contains("cards") || stat.label == "Fouls" ? 0.5 : stat.homeShare ?? 0.5
        return HStack(spacing: z(10)) {
            figure(stat.text(stat.home), leads: share > 0.5, color: Club.color(match.home))
            Text(stat.label).foregroundStyle(Palette.secondaryText).frame(width: z(120))
            figure(stat.text(stat.away), leads: share < 0.5, color: Club.color(match.away))
        }
        .frame(maxWidth: .infinity).frame(height: z(28))
        .accessibilityElement().accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(stat.label): \(match.home.name) \(stat.text(stat.home)), \(match.away.name) \(stat.text(stat.away))")
    }

    private func figure(_ text: String, leads: Bool, color: Color) -> some View {
        Text(text).font(.score(17)).monospacedDigit().foregroundStyle(leads ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: z(58), height: z(24)).background(leads ? color : .clear, in: .rect(cornerRadius: 6))
    }
}

private struct TableCard: View {
    @Environment(ScoreStore.self) private var store
    let league: League
    let isFull: Bool
    @State private var isRoomy = false
    /// Won, drawn and lost fill the gap between a team and its points when there is one.
    private var showsAll: Bool { isFull || isRoomy }
    let showFull: () -> Void

    var body: some View {
        let rows = store.tables[league] ?? [], roomyWidth = z(600)
        VStack(alignment: .leading, spacing: z(8)) {
            if !isFull { CardTitle("Table") }
            line("#", "P", "W", "D", "L", "GD", "Pts") {
                Text("Team")
            } form: { Text("Form") }
            .font(.z(.callout)).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
            Divider()
            if rows.isEmpty {
                Text("The table isn't available right now.").foregroundStyle(Palette.secondaryText)
            } else if isFull {
                ScrollView { list(rows) }
            } else {
                GeometryReader { geometry in
                    list(Array(rows.prefix(max(1, Int(geometry.size.height / z(36))))))
                }
                Button(action: showFull) { MoreLabel("Full Table") }.controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: Bool.self) { $0.size.width > roomyWidth } action: { isRoomy = $0 }
        .modifier(Card())
    }

    private func list(_ rows: [Standing]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                Button { store.open(row.team) } label: {
                    line("\(row.rank)", "\(row.played)", "\(row.won)", "\(row.drawn)", "\(row.lost)",
                         row.goalDifference.formatted(.number.sign(strategy: .always(includingZero: false))), "\(row.points)") {
                        Crest(team: row.team, size: z(20))
                        Text(row.team.shortName).lineLimit(1)
                        YourStar(team: row.team).font(.z(.caption2)).foregroundStyle(Palette.secondaryText)
                    } form: { FormBadges(teamID: row.id, league: league) }
                    .frame(height: z(36)).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .modifier(HoverRow(inset: 0))
                .accessibilityLabel("\(row.spoken(in: league)), \(isFull ? "won \(row.won), drawn \(row.drawn), lost \(row.lost), " : "")last five: \(store.spokenForm(of: row.id, in: league))")
                .accessibilityInputLabels([row.team.shortName])
                .accessibilityHint("Opens the team's page")
                if isFull, row.rank == league.lastSafeRank { RelegationLine() }
            }
        }
    }

    private func line(_ rank: String, _ played: String, _ won: String, _ drawn: String, _ lost: String, _ difference: String,
                      _ points: String, @ViewBuilder team: () -> some View, @ViewBuilder form: () -> some View) -> some View {
        HStack(spacing: z(6)) {
            Text(rank).foregroundStyle(Palette.secondaryText).frame(width: z(20), alignment: .trailing)
            HStack(spacing: z(8)) { team() }.padding(.leading, z(4))
            Spacer(minLength: 0)
            Group {
                Text(played)
                if showsAll { Text(won); Text(drawn); Text(lost) }
            }
            .frame(width: z(showsAll ? 40 : 24), alignment: .trailing)
            Text(difference).frame(width: z(showsAll ? 50 : 32), alignment: .trailing)
            Text(points).fontWeight(.semibold).frame(width: z(showsAll ? 50 : 28), alignment: .trailing)
            form().frame(width: z(118), alignment: .leading).padding(.leading, z(8))
        }
        .monospacedDigit()
    }
}

private struct LeadersCard: View {
    @Environment(ScoreStore.self) private var store
    let league: League
    let limit: Int
    @State private var hasTried = false

    var body: some View {
        HStack(alignment: .top, spacing: z(28)) {
            LeaderList(title: "Top scorers", unit: "goals", leaders: store.leaders[league]?.scorers ?? [], isLoading: !hasTried, league: league, limit: limit)
            LeaderList(title: "Most assists", unit: "assists", leaders: store.leaders[league]?.assists ?? [], isLoading: !hasTried, league: league, limit: limit)
        }
        // Again when the table changes, because that means there are new results.
        .task(id: store.tables[league]) {
            await store.loadLeaders(of: league)
            hasTried = true
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(Card())
    }
}

private struct LeaderList: View {
    @Environment(ScoreStore.self) private var store
    let title: String
    let unit: String
    let leaders: [Leader]
    let isLoading: Bool
    let league: League
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: z(8)) {
            CardTitle(title)
            Divider()
            if leaders.isEmpty { Text(isLoading ? "Loading…" : "Not available right now.").foregroundStyle(Palette.secondaryText) }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(leaders.prefix(limit).enumerated()), id: \.element.id) { index, leader in
                        HStack(spacing: z(10)) {
                            if let id = leader.teamID, let team = store.standing(of: id, in: league)?.team { Crest(team: team, size: z(26)) }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(leader.name).lineLimit(1)
                                Text(leader.teamName).font(.z(.callout)).foregroundStyle(Palette.secondaryText).lineLimit(1)
                            }
                            Spacer()
                            Text("\(leader.value)").foregroundStyle(index == 0 ? .white : .primary).fontWeight(.semibold).monospacedDigit().frame(width: z(32), height: z(24))
                                .background(index == 0 ? Palette.accent : .clear, in: .rect(cornerRadius: 6))
                        }
                        .frame(height: z(40))
                        .accessibilityElement()
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityLabel("\(leader.name), \(leader.teamName), \(leader.value) \(unit)")
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Every followed team at a glance.
private struct YourTeamsCard: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: z(8)) {
            CardTitle("Your teams")
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.followedTeamList) { team in
                        Button { store.open(team) } label: { row(team) }.buttonStyle(.plain)
                            .modifier(HoverRow(inset: 0))
                            .accessibilityInputLabels([team.shortName])
                            .accessibilityHint("Opens the team's page")
                    }
                    if store.followedTeamList.isEmpty { Text("Follow a team to see it here.").foregroundStyle(Palette.secondaryText) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(Card())
    }

    private func row(_ team: Team) -> some View {
        HStack(spacing: z(12)) {
            Crest(team: team, size: z(32))
            VStack(alignment: .leading, spacing: z(2)) {
                HStack(spacing: z(6)) {
                    Text(team.shortName).fontWeight(.semibold)
                    if let league = store.mainLeague(of: team.id), let standing = store.standing(of: team.id, in: league) {
                        Text("\(standing.rank.ordinal), \(league.name)").foregroundStyle(Palette.secondaryText)
                    }
                }
                .lineLimit(1)
                if let live = store.liveMatch(of: team.id) {
                    Text("\(live.home.shortName) \(live.homeScore)–\(live.awayScore) \(live.away.shortName), \(live.statusText)").foregroundStyle(.live)
                } else if let next = store.nextMatch(of: team.id) {
                    Text("\(next.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) v \(next.opponent(of: team.id).shortName)")
                        .font(.z(.callout)).foregroundStyle(Palette.secondaryText).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            FormBadges(teamID: team.id)
        }
        .frame(height: z(54)).contentShape(.rect)
    }
}
