import SwiftUI

/// A league's latest week, beside the timeline: quick questions, the front page and how the table moved.
struct WeekPage: View {
    @Environment(ScoreStore.self) private var store
    @State private var league = League.premierLeague

    var body: some View {
        VStack(spacing: z(12)) {
            Picker("League", selection: $league) {
                // The Champions League doesn't play every week.
                ForEach(League.allCases.filter { $0 != .championsLeague }) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            if store.hidesScores {
                VStack(spacing: z(10)) {
                    Text("This page gives results away.").font(.z(.headline))
                    Button("Show Scores") { store.hidesScores = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let week = store.week(in: league) {
                ScrollView {
                    VStack(spacing: z(12)) {
                        QuickQuestions(league: league)
                        FrontPage(week: week, league: league)
                        MoversCard(week: week, league: league)
                    }
                    .frame(maxWidth: z(980)).frame(maxWidth: .infinity)
                }
                .id(league)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(12).background(Palette.window)
    }
}

private struct WeekCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(z(20)).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .contain)
    }
}

// MARK: Front page

private struct FrontPage: View {
    @Environment(ScoreStore.self) private var store
    let week: Week
    let league: League
    @State private var hasTriedLeaders = false

    var body: some View {
        let summary = AppleAI.shared.texts["summary-\(week.key)"]
        VStack(alignment: .leading, spacing: z(12)) {
            HStack {
                Text("The week in \(league == .laLiga ? "" : "the ")\(league.name)")
                Spacer()
                Text(week.dates)
            }
            .foregroundStyle(Palette.secondaryText)
            Divider()
            Text(week.headline).font(.system(size: z(24), weight: .bold))
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let summary {
                Text(summary.words).font(.z(.title3)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } else {
                Text("Writing…").foregroundStyle(Palette.secondaryText)
            }
            if let summary {
                AILabel(title: "Summary", isAI: summary.isAI)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: z(190)), spacing: z(24), alignment: .top)], alignment: .leading, spacing: z(20)) {
                if let match = week.biggestWin {
                    tile("Biggest win") {
                        HStack(spacing: z(10)) {
                            Crest(team: match.home, size: z(34))
                            Text("\(match.homeScore)–\(match.awayScore)").font(.system(size: z(28), weight: .bold)).monospacedDigit()
                            Crest(team: match.away, size: z(34))
                        }
                        Button("\(match.home.shortName) v \(match.away.shortName)") { store.reveal(matchID: match.id) }
                            .buttonStyle(.readableLink).help("Show in Timeline")
                    }
                }
                tile("Climbers") { moves(week.climbers) }
                tile("Fallers") { moves(week.fallers) }
                tile("Sent off") {
                    if week.sendingsOff.isEmpty { Text("Nobody this week") }
                    ForEach(week.sendingsOff.prefix(4)) { red in
                        line(red.team, red.event.player ?? red.team.shortName, red.event.minute)
                    }
                    if week.sendingsOff.count > 4 { Text("and \(week.sendingsOff.count - 4) more").foregroundStyle(Palette.secondaryText) }
                }
                tile("Season's top scorers") { leaders(store.leaders[league]?.scorers) }
                tile("Season's most assists") { leaders(store.leaders[league]?.assists) }
            }
            .padding(.top, z(4))
            YourWeek(week: week)
        }
        .modifier(WeekCard())
        .task(id: store.tables[league]) {
            await store.loadLeaders(of: league)
            hasTriedLeaders = true
        }
        .task(id: week.key) {
            await AppleAI.shared.write("summary-\(week.key)", week.summaryBrief, savedAs: "summary-\(league.rawValue)")
        }
    }

    private func tile(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: z(7)) {
            Rectangle().fill(.primary).frame(height: 1)
            Text(title).font(.z(.headline)).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ team: Team?, _ name: String, _ value: String, color: Color = .primary) -> some View {
        HStack(spacing: z(7)) {
            if let team { Crest(team: team, size: z(20)) }
            Text(name).lineLimit(1)
            Spacer(minLength: z(6))
            Text(value).foregroundStyle(color).fontWeight(.medium).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func moves(_ moves: [Week.Move]) -> some View {
        if moves.isEmpty { Text("Nobody this week") }
        ForEach(moves) { move in
            line(move.team, move.team.shortName, "\(move.change > 0 ? "▲" : "▼") \(abs(move.change)) to \(move.now.rank.ordinal)", color: move.change > 0 ? Palette.live : Palette.relegation)
        }
    }

    @ViewBuilder private func leaders(_ leaders: [Leader]?) -> some View {
        if (leaders ?? []).isEmpty { Text(hasTriedLeaders ? "Not available right now" : "Loading…").foregroundStyle(Palette.secondaryText) }
        ForEach((leaders ?? []).prefix(3)) { leader in
            line(leader.teamID.flatMap { store.standing(of: $0, in: league)?.team }, leader.name, "\(leader.value)")
        }
    }
}

/// How each followed team did. A view of its own, so following one doesn't redraw the page.
private struct YourWeek: View {
    @Environment(ScoreStore.self) private var store
    let week: Week

    var body: some View {
        let mine = store.followedTeamList.compactMap { team in week.sentence(about: team.id).map { (team, $0) } }
        if !mine.isEmpty {
            Divider()
            ForEach(mine, id: \.0.id) { team, sentence in
                HStack(spacing: z(8)) {
                    Image(systemName: "star.fill").foregroundStyle(Palette.star).accessibilityLabel("Your team")
                    Crest(team: team, size: z(22))
                    Text(sentence)
                }
            }
        }
    }
}

// MARK: Table movers

/// The league table, whose rows slide from last week's places to this week's.
private struct MoversCard: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let week: Week
    let league: League
    @State private var showsNow = true
    @State private var hasPlayed = false

    private var rowHeight: CGFloat { z(36) }

    var body: some View {
        VStack(alignment: .leading, spacing: z(12)) {
            HStack {
                VStack(alignment: .leading, spacing: z(2)) {
                    Text("How the table moved").font(.z(.title2)).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                    Text(caption).foregroundStyle(Palette.secondaryText)
                }
                Spacer()
                Picker("Table", selection: Binding { showsNow } set: { move(to: $0) }) {
                    Text("Before").tag(false)
                    Text("Now").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack(alignment: .top, spacing: z(6)) {
                // The places stay put while the teams move past them.
                VStack(spacing: 0) {
                    ForEach(1...week.moves.count, id: \.self) { place in
                        Text("\(place)").monospacedDigit().foregroundStyle(Palette.secondaryText)
                            .frame(width: z(26), height: rowHeight, alignment: .trailing)
                    }
                }
                .accessibilityHidden(true)
                ZStack(alignment: .top) {
                    ForEach(week.moves) { move in
                        MoverRow(move: move, league: league, showsNow: showsNow)
                            .frame(height: rowHeight - z(4)).padding(.vertical, z(2))
                            .offset(y: CGFloat((showsNow ? move.now.rank : move.before) - 1) * rowHeight)
                            // The biggest movers pass in front.
                            .zIndex(Double(abs(move.change)))
                    }
                    if let safe = league.lastSafeRank { relegationLine.offset(y: CGFloat(safe) * rowHeight - z(7)).zIndex(100) }
                }
                .frame(height: rowHeight * CGFloat(week.moves.count), alignment: .top)
            }
        }
        .modifier(WeekCard())
        .onScrollVisibilityChange(threshold: 0.35) { isVisible in
            guard isVisible, !hasPlayed, !reduceMotion, store.page == .timeline else { return }
            hasPlayed = true
            showsNow = false
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                move(to: true)
            }
        }
    }

    private var caption: String {
        let up = week.moves.count { $0.change > 0 }, down = week.moves.count { $0.change < 0 }
        return "\(up) up, \(down) down, \(week.moves.count - up - down) in the same place"
    }

    private func move(to now: Bool) {
        withAnimation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.12)) { showsNow = now }
    }

    private var relegationLine: some View {
        HStack(spacing: z(8)) {
            Rectangle().fill(Palette.relegation).frame(height: 1)
            Text("Relegation").font(.z(.caption)).foregroundStyle(Palette.relegation)
                .padding(.horizontal, z(4)).background(Palette.card, in: .rect(cornerRadius: 3))
        }
        .frame(height: z(14)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct MoverRow: View {
    @Environment(ScoreStore.self) private var store
    @State private var isHovered = false
    let move: Week.Move
    let league: League
    let showsNow: Bool

    var body: some View {
        Button { store.open(move.team) } label: {
            HStack(spacing: z(9)) {
                Crest(team: move.team, size: z(22))
                Text(move.team.shortName).fontWeight(store.isFollowing(move.team) ? .bold : .medium).lineLimit(1)
                if store.isFollowing(move.team) { Image(systemName: "star.fill").font(.z(.caption)).foregroundStyle(Palette.star) }
                Spacer(minLength: z(8))
                HStack(spacing: z(14)) { ForEach(move.results.suffix(2)) { result($0) } }
                    .opacity(showsNow ? 1 : 0)
                Text(showsNow && move.pointsGained > 0 ? "+\(move.pointsGained)" : "").foregroundStyle(Palette.secondaryText)
                    .frame(width: z(26), alignment: .trailing)
                Text("\(showsNow ? move.now.points : move.now.points - move.pointsGained)").fontWeight(.semibold)
                    .contentTransition(.numericText()).frame(width: z(28), alignment: .trailing)
                Text(move.change == 0 ? "–" : "\(move.change > 0 ? "▲" : "▼") \(abs(move.change))").fontWeight(.semibold)
                    .foregroundStyle(move.change == 0 ? Palette.secondaryText : color)
                    .opacity(showsNow ? 1 : 0)
                    .frame(width: z(40), alignment: .trailing)
            }
            .monospacedDigit().padding(.horizontal, z(10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if move.change != 0 { color.opacity(0.13) } }
            .background(isHovered ? Palette.raised : move.change == 0 ? Palette.raised.opacity(0.35) : .clear)
            .background(Palette.card)
            .clipShape(.rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Open \(move.team.shortName)'s page")
        .accessibilityLabel(spoken).accessibilityHint("Opens the team's page")
        .accessibilitySortPriority(Double(-move.now.rank))
    }

    private var color: Color { move.change > 0 ? Palette.live : Palette.relegation }

    /// "W 3–0 Fulham", with this team's goals first.
    private func result(_ match: Match) -> some View {
        let score = match.score(for: move.id), result = match.result(for: move.id), opponent = match.opponent(of: move.id)
        return HStack(spacing: z(6)) {
            Text(result.rawValue).font(.z(.caption)).fontWeight(.semibold).foregroundStyle(.white)
                .frame(width: z(19), height: z(19)).background(result.color, in: .rect(cornerRadius: z(5)))
            Text("\(score.own)–\(score.other)")
            Crest(team: opponent, size: z(18))
        }
        .fixedSize()
    }

    private var spoken: String {
        let place = move.change == 0 ? "\(move.now.rank.ordinal), no change" : "\(move.now.rank.ordinal), \(move.change > 0 ? "up" : "down") from \(move.before.ordinal)"
        let down = league.lastSafeRank.map { move.now.rank > $0 } ?? false
        return ([move.team.name, place, "\(move.now.points) points"] + move.results.map(\.resultSentence)).joined(separator: ", ") + (down ? ", in the relegation places" : "")
    }
}
