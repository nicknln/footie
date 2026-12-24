import SwiftUI

/// What goes with an answer's words: matches, scorers, a table, players or numbers.
struct AnswerContent: View {
    @Environment(ScoreStore.self) private var store
    let asked: ScoreStore.Asked

    var body: some View {
        if let answer = asked.answer {
            if !answer.matches.isEmpty, !isRepeat { matches(answer.matches) }
            if answer.context?.topic == .scorers, let match = answer.matches.first, !store.hides(match), !match.scorers.isEmpty {
                list { ForEach(match.scorers) { scorer($0) } }
            }
            if !answer.standings.isEmpty { list { ForEach(answer.standings) { line($0, in: answer) } } }
            if !answer.leaders.isEmpty { list { ForEach(answer.leaders) { player($0) } } }
            if !answer.stats.isEmpty { list { ForEach(answer.stats) { stat($0) } } }
        }
    }

    /// A follow-up about the same match doesn't show it twice.
    private var isRepeat: Bool {
        guard let index = store.conversation.firstIndex(where: { $0.id == asked.id }), index > 0 else { return false }
        return store.conversation[index - 1].answer?.matches == asked.answer?.matches
    }

    @ViewBuilder private func matches(_ matches: [Match]) -> some View {
        if matches.count == 1 {
            AnswerMatch(match: store.match(matches[0].id) ?? matches[0], isColoured: true)
        } else {
            VStack(alignment: .leading, spacing: z(6)) {
                ForEach(days(matches), id: \.0) { day, matches in
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.z(.subheadline)).foregroundStyle(Palette.secondaryText)
                        .padding(.top, z(4)).accessibilityAddTraits(.isHeader)
                    ForEach(matches) { AnswerMatch(match: store.match($0.id) ?? $0, isColoured: false) }
                }
            }
        }
    }

    private func days(_ matches: [Match]) -> [(Date, [Match])] {
        var days: [(Date, [Match])] = []
        for match in matches {
            let day = Calendar.current.startOfDay(for: match.kickoff)
            if days.last?.0 == day { days[days.count - 1].1.append(match) } else { days.append((day, [match])) }
        }
        return days
    }

    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
    }

    private func scorer(_ scorer: Match.Scorer) -> some View {
        HStack(spacing: z(10)) {
            Crest(team: scorer.team, size: z(20))
            Text(scorer.name).lineLimit(1)
            Spacer(minLength: z(8))
            Text(scorer.minutes.joined(separator: ", ")).foregroundStyle(Palette.secondaryText).monospacedDigit()
        }
        .padding(.horizontal, z(8)).frame(height: z(30))
        .accessibilityElement().accessibilityLabel("\(scorer.name), \(scorer.team.shortName), \(scorer.minutes.joined(separator: ", "))")
    }

    private func line(_ line: Standing, in answer: Answer) -> some View {
        let isAsked = answer.context?.teams.contains { $0.id == line.id } == true
        return Button { store.open(line.team) } label: {
            HStack(spacing: z(10)) {
                Text("\(line.rank)").foregroundStyle(Palette.secondaryText).frame(width: z(24), alignment: .trailing)
                Crest(team: line.team, size: z(20))
                Text(line.team.shortName).fontWeight(isAsked ? .bold : .regular).lineLimit(1)
                Spacer(minLength: z(8))
                // The number that was asked about, or points.
                let figure = answer.context?.figure.flatMap { $0.label == nil ? nil : $0 }
                Text(figure?.label ?? "\(line.played) played").foregroundStyle(Palette.secondaryText)
                Text(figure.map { $0.text($0.value(line, teams: store.mainLeague(of: line.id).flatMap { store.tables[$0]?.count } ?? 20)) } ?? "\(line.points)")
                    .fontWeight(.semibold).frame(width: z(32), alignment: .trailing)
            }
            .monospacedDigit().padding(.horizontal, z(8)).frame(height: z(30)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(isAsked ? Palette.selected : .clear, in: .rect(cornerRadius: 6))
        .accessibilityLabel("\(line.rank.ordinal), \(line.team.shortName), \(Standing.points(line.points)) from \(line.played) matches"
            + (answer.context?.figure.flatMap { figure in figure.label.map { ", \($0) \(figure.text(figure.value(line, teams: store.mainLeague(of: line.id).flatMap { store.tables[$0]?.count } ?? 20)))" } } ?? ""))
    }

    private func player(_ player: Leader) -> some View {
        HStack(spacing: z(10)) {
            Text(player.name).lineLimit(1)
            Text(player.teamName).foregroundStyle(Palette.secondaryText).lineLimit(1)
            Spacer(minLength: z(8))
            Text("\(player.value)").fontWeight(.semibold).monospacedDigit()
        }
        .padding(.horizontal, z(8)).frame(height: z(30)).accessibilityElement(children: .combine)
    }

    private func stat(_ stat: MatchDetail.Stat) -> some View {
        HStack {
            Text(stat.text(stat.home)).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .trailing)
            Text(stat.label).foregroundStyle(Palette.secondaryText).frame(width: z(150))
            Text(stat.text(stat.away)).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
        }
        .monospacedDigit().padding(.horizontal, z(8)).frame(height: z(28)).accessibilityElement(children: .combine)
    }
}

/// One match in an answer, in its clubs' colours if it's the only one. Clicking it opens the large card.
private struct AnswerMatch: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    let isColoured: Bool

    var body: some View {
        Button { store.expand(match, from: nil) } label: {
            HStack(spacing: z(10)) {
                name(match.home).frame(maxWidth: .infinity, alignment: .trailing)
                crest(match.home)
                VStack(spacing: 0) {
                    if store.hides(match) {
                        Image(systemName: "eye.slash").font(.z(.title3))
                    } else {
                        Text(match.hasScore ? "\(match.homeScore)–\(match.awayScore)" : match.statusText)
                            .font(.score(isColoured ? 24 : 18)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    }
                    if match.hasScore { Text(match.statusText).font(.z(.caption)).fontWeight(.semibold) }
                }
                .frame(width: z(76))
                crest(match.away)
                name(match.away).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isColoured ? .white : .primary)
            .padding(.horizontal, z(12)).frame(height: z(isColoured ? 58 : 44))
            .background { if isColoured { ClubGradient(match: match) } else { Palette.raised.opacity(0.6) } }
            .clipShape(.rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.spoken(match)).accessibilityHint("Shows details")
    }

    private func name(_ team: Team) -> some View { Text(team.shortName).fontWeight(isColoured ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.7) }
    @ViewBuilder private func crest(_ team: Team) -> some View { if isColoured { CrestDisc(team: team, size: z(34)) } else { Crest(team: team, size: z(24)) } }
}
