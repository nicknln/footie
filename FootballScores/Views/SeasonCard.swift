import SwiftUI

/// How a team's league season has gone: a summary, where it stands in the table, and the main numbers.
struct SeasonCard: View {
    @Environment(ScoreStore.self) private var store
    let team: Team
    let league: League
    @State private var hasTried = false

    var body: some View {
        Group {
            if store.hidesScores {
                Text("Hidden because it gives results away.").foregroundStyle(Palette.secondaryText)
            } else if let season = store.season(of: team.id, in: league) {
                VStack(alignment: .leading, spacing: z(16)) {
                    Text(season.summary).font(.z(.title3)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    WhereTheyStand(standing: season.standing, league: league)
                    Divider()
                    if season.points.isEmpty {
                        Text(hasTried ? "The rest of the season's results aren't available right now." : "Loading the season's results…")
                            .foregroundStyle(Palette.secondaryText)
                    } else {
                        numbers(season)
                    }
                }
            } else {
                Text("The season hasn't started yet.").foregroundStyle(Palette.secondaryText)
            }
        }
        .padding(z(16)).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: 12))
        .task {
            await store.loadSeason(of: league)
            hasTried = true
        }
    }

    // MARK: Numbers

    private func numbers(_ season: Season) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: z(165)), spacing: z(20), alignment: .top)], alignment: .leading, spacing: z(14)) {
            tile("At home") { record(season.record(atHome: true)) }
            tile("Away") { record(season.record(atHome: false)) }
            tile("Clean sheets") { Text("\(season.cleanSheets) of \(season.points.count)") }
            if let top = season.topScorers {
                tile(top.names.count == 1 ? "Top scorer" : "Top scorers") {
                    Text(top.names.count > 2 ? "\(top.names.count) players, \(top.goals) each" : "\(top.names.joined(separator: ", ")), \(top.goals)")
                }
            }
            if let match = season.biggestWin { tile("Biggest win") { score(match) } }
            if let match = season.heaviestDefeat { tile("Heaviest defeat") { score(match) } }
        }
    }

    private func tile(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: z(4)) {
            Text(title).font(.z(.callout)).foregroundStyle(Palette.secondaryText)
            content().fontWeight(.semibold).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func record(_ record: Season.Record) -> some View {
        Text("\(record.won) won, \(record.drawn) drawn, \(record.lost) lost")
    }

    private func score(_ match: Match) -> some View {
        let score = match.score(for: team.id), opponent = match.opponent(of: team.id)
        return HStack(spacing: z(6)) {
            Text("\(score.own)–\(score.other)")
            Crest(team: opponent, size: z(18))
            Text("\(opponent.shortName) (\(match.home.id == team.id ? "home" : "away"))").lineLimit(1)
        }
    }
}

/// A team's position in large type, beside the teams just above and below it.
private struct WhereTheyStand: View {
    @Environment(ScoreStore.self) private var store
    let standing: Standing
    let league: League
    @State private var width: CGFloat = 800

    var body: some View {
        let table = store.tables[league] ?? []
        let isNarrow = width < z(520)
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: z(14))) : AnyLayout(HStackLayout(spacing: z(28)))
        layout {
            VStack(alignment: .leading, spacing: z(4)) {
                Text(standing.rank.ordinal).font(.score(isNarrow ? 56 : 76))
                Text(standing.place(in: table, lastSafeRank: league.lastSafeRank)).font(.z(.title3)).fontWeight(.medium)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            VStack(spacing: z(3)) {
                ForEach(standing.neighbours(in: table)) { line in
                    if line.id == standing.id {
                        row(line)
                    } else {
                        Button { store.open(line.team) } label: { row(line).modifier(HoverRow(inset: 0)).contentShape(.rect) }.buttonStyle(.plain)
                    }
                    if line.rank == league.lastSafeRank { RelegationLine() }
                }
            }
            .frame(maxWidth: isNarrow ? .infinity : z(380))
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func row(_ line: Standing) -> some View {
        let isOwn = line.id == standing.id, gap = line.points - standing.points
        let quiet = isOwn ? AnyShapeStyle(.white) : AnyShapeStyle(Palette.secondaryText)
        return HStack(spacing: z(8)) {
            Text("\(line.rank)").foregroundStyle(quiet).frame(width: z(22), alignment: .trailing)
            Crest(team: line.team, size: z(20)).padding(z(2)).background(isOwn ? .white : .clear, in: .circle)
            Text(line.team.shortName).fontWeight(isOwn ? .bold : .regular).lineLimit(1)
            Spacer(minLength: z(6))
            Text(isOwn ? Standing.points(line.points) : gap == 0 ? "level" : "\(abs(gap)) \(gap > 0 ? "ahead" : "behind")")
                .foregroundStyle(quiet).fixedSize()
        }
        .foregroundStyle(isOwn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).monospacedDigit()
        .padding(.horizontal, z(10)).frame(height: z(isOwn ? 40 : 32))
        .background(isOwn ? Club.color(line.team) : .clear, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken(in: league))
    }
}
