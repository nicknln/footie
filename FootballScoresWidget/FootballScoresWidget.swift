import SwiftUI
import WidgetKit

@main
struct FootballScoresWidgets: WidgetBundle {
    var body: some Widget {
        MatchWidget()
        WeekWidget()
    }
}

struct MatchWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "match", intent: ChooseTeam.self, provider: TeamTimeline()) { MatchWidgetView(entry: $0) }
            .configurationDisplayName("Match")
            .description("Your team's next match, or the score while they play.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "week", intent: ChooseTeam.self, provider: TeamTimeline()) { WeekWidgetView(entry: $0) }
            .configurationDisplayName("Your Team")
            .description("Your team's place, form and next matches.")
            .supportedFamilies([.systemMedium])
    }
}

/// Shown until there's a team, or when the scores can't be reached.
private struct Message: View {
    let content: TeamEntry.Content

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "soccerball").font(.title)
            if case .noTeam = content {
                Text("Right-click and choose Edit Widget to pick your team.")
            } else {
                Text("Scores unavailable")
            }
        }
        .font(.callout).multilineTextAlignment(.center)
        .containerBackground(.background, for: .widget)
    }
}

private struct WidgetCrest: View {
    let team: Team
    let week: TeamWeek
    let size: CGFloat
    var hasDisc = true

    var body: some View {
        Group {
            if let image = week.crests[team.id] {
                Image(decorative: image, scale: 2).resizable().interpolation(.high).widgetAccentedRenderingMode(.fullColor).scaledToFit()
            } else {
                Image(systemName: "shield").resizable().scaledToFit().foregroundStyle(.gray)
            }
        }
        .frame(width: size * (hasDisc ? 0.7 : 1), height: size * (hasDisc ? 0.7 : 1))
        .frame(width: size, height: size)
        .background { if hasDisc { Circle().fill(.white) } }
    }
}

struct MatchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TeamEntry

    var body: some View {
        if case .team(let week) = entry.content, let match = week.current ?? week.fixtures.first {
            Group { if family == .systemSmall { small(match, week) } else { medium(match, week) } }
                .foregroundStyle(.white)
        } else if case .team(let week) = entry.content {
            Text("No matches listed for \(week.team.shortName) yet.").font(.callout).multilineTextAlignment(.center)
                .containerBackground(.background, for: .widget)
        } else {
            Message(content: entry.content)
        }
    }

    private func small(_ match: Match, _ week: TeamWeek) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: -8) { WidgetCrest(team: match.home, week: week, size: 42); WidgetCrest(team: match.away, week: week, size: 42) }
            Spacer(minLength: 0)
            if match.hasScore {
                Text("\(match.homeScore)–\(match.awayScore)").font(.system(size: 34, weight: .bold).width(.condensed)).monospacedDigit()
                Text("v \(match.opponent(of: week.team.id).shortName)").font(.headline).lineLimit(1)
                status(match)
            } else {
                countdown(match, size: 24)
                Text("v \(match.opponent(of: week.team.id).shortName)").font(.headline).lineLimit(1)
                Text(match.kickoff.formatted(.dateTime.weekday(.abbreviated).hour().minute())).font(.callout)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            let color = Club.color(week.team)
            LinearGradient(colors: [color, color.mix(with: .black, by: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func medium(_ match: Match, _ week: TeamWeek) -> some View {
        HStack(spacing: 4) {
            side(match.home, week)
            VStack(spacing: 2) {
                if match.hasScore {
                    Text("\(match.homeScore)–\(match.awayScore)").font(.system(size: 44, weight: .bold).width(.condensed)).monospacedDigit()
                    status(match)
                } else {
                    Text(match.statusText).font(.system(size: 34, weight: .bold).width(.condensed)).monospacedDigit()
                    Text(match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.callout)
                }
            }
            .lineLimit(1).fixedSize()
            side(match.away, week)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            let middle = Color(white: 0.09)
            LinearGradient(stops: [.init(color: Club.color(match.home), location: 0.3), .init(color: middle, location: 0.42),
                                   .init(color: middle, location: 0.58), .init(color: Club.color(match.away), location: 0.7)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }

    private func side(_ team: Team, _ week: TeamWeek) -> some View {
        VStack(spacing: 6) {
            WidgetCrest(team: team, week: week, size: 56)
            Text(team.shortName).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    /// Counts down by itself between updates.
    private func countdown(_ match: Match, size: CGFloat) -> some View {
        Text(match.kickoff, style: .relative).font(.system(size: size, weight: .bold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.6)
    }

    /// A widget can be a few minutes behind, so a live score says when it was checked.
    private func status(_ match: Match) -> some View {
        Text(match.isLive ? "\(match.statusText) at \(entry.date.formatted(date: .omitted, time: .shortened))" : "Full time")
            .font(.callout).fontWeight(.semibold)
            .foregroundStyle(match.isLive ? Color(red: 0.3, green: 0.88, blue: 0.45) : .white)
    }
}

struct WeekWidgetView: View {
    let entry: TeamEntry

    var body: some View {
        if case .team(let week) = entry.content {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 1) {
                    if let standing = week.standing {
                        Text(ordinal(standing.rank)).font(.system(size: 42, weight: .bold).width(.condensed))
                    }
                    Text(week.team.shortName).font(.headline).lineLimit(1)
                    if let standing = week.standing { Text("\(standing.points) points").font(.callout).foregroundStyle(.secondary) }
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        ForEach(Array(week.recent.enumerated()), id: \.offset) { _, result in
                            Text(result.rawValue).font(.caption2.bold()).foregroundStyle(.white).frame(width: 18, height: 18)
                                .background(color(result), in: .rect(cornerRadius: 4))
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(week.fixtures) { match in
                        let opponent = match.opponent(of: week.team.id)
                        HStack(spacing: 7) {
                            WidgetCrest(team: opponent, week: week, size: 20, hasDisc: false)
                            Text(opponent.shortName).fontWeight(.medium).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(match.kickoff.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(.secondary).fixedSize()
                        }
                        .font(.callout)
                    }
                    if week.fixtures.isEmpty { Text("No fixtures listed yet.").font(.callout) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .containerBackground(.background, for: .widget)
        } else {
            Message(content: entry.content)
        }
    }

    private func ordinal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: number as NSNumber) ?? "\(number)"
    }

    private func color(_ result: MatchResult) -> Color {
        switch result {
        case .win: Color(red: 0.13, green: 0.5, blue: 0.26)
        case .draw: Color(white: 0.4)
        case .loss: Color(red: 0.77, green: 0.2, blue: 0.22)
        }
    }
}
