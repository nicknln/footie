import ImageIO
import WidgetKit

struct TeamEntry: TimelineEntry {
    enum Content: Sendable {
        case noTeam, unavailable
        case team(TeamWeek)
    }
    let date: Date
    let content: Content
}

/// Everything the widgets show about a team.
struct TeamWeek: Sendable {
    let team: Team
    let standing: Standing?
    /// Being played, or finished within the last few hours.
    let current: Match?
    let fixtures: [Match]
    let recent: [MatchResult]
    /// Small crests by team, because widgets can't load pictures while they're drawn.
    let crests: [Team.ID: CGImage]
}

struct TeamTimeline: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TeamEntry { TeamEntry(date: .now, content: .noTeam) }

    func snapshot(for configuration: ChooseTeam, in context: Context) async -> TeamEntry { await entry(for: configuration.team) }

    func timeline(for configuration: ChooseTeam, in context: Context) async -> Timeline<TeamEntry> {
        let entry = await entry(for: configuration.team)
        return Timeline(entries: [entry], policy: .after(Self.nextUpdate(after: entry)))
    }

    /// Often during a match, then not until the next one is about to start.
    static func nextUpdate(after entry: TeamEntry) -> Date {
        guard case .team(let week) = entry.content else { return entry.date.addingTimeInterval(1800) }
        if week.current?.isLive == true { return entry.date.addingTimeInterval(300) }
        let kickoff = week.fixtures.first.map { max($0.kickoff.addingTimeInterval(60), entry.date.addingTimeInterval(300)) }
        return min(kickoff ?? .distantFuture, entry.date.addingTimeInterval(6 * 3600))
    }

    private func entry(for choice: TeamChoice?) async -> TeamEntry {
        guard let choice, let league = choice.league else { return TeamEntry(date: .now, content: .noTeam) }
        guard let week = try? await Self.load(choice.teamID, in: league) else { return TeamEntry(date: .now, content: .unavailable) }
        return TeamEntry(date: .now, content: .team(week))
    }

    private static func load(_ teamID: Team.ID, in league: League) async throws -> TeamWeek {
        let provider = ESPNScoreProvider(), now = Date.now, calendar = Calendar.current
        let table = try await provider.table(of: league)
        let first = calendar.dateInterval(of: .month, for: now)?.start ?? now
        var matches: [Match] = []
        // One at a time, because widgets are allowed little memory.
        for month in [-1, 0, 1].compactMap({ calendar.date(byAdding: .month, value: $0, to: first) }) {
            matches += try await provider.matches(in: league, monthOf: month.addingTimeInterval(12 * 3600)).filter { $0.involves([teamID]) }
        }
        // The monthly lists can lag behind, so today's scores come from today's list.
        let today = try await provider.matches(in: league, on: now).filter { $0.involves([teamID]) }
        matches = (matches.filter { match in !today.contains { $0.id == match.id } } + today).sorted { $0.kickoff < $1.kickoff }

        let standing = table.first { $0.id == teamID }
        guard let team = standing?.team ?? matches.first.map({ $0.home.id == teamID ? $0.home : $0.away }) else { throw CocoaError(.fileNoSuchFile) }
        let fixtures = Array(matches.filter { $0.phase == .scheduled && $0.kickoff > now.addingTimeInterval(-3 * 3600) }.prefix(4))
        let current = matches.last { $0.isLive || ($0.isFinished && now.timeIntervalSince($0.kickoff) < 6 * 3600) }
        var crests: [Team.ID: CGImage] = [:]
        for club in Set([team] + (fixtures + [current].compactMap { $0 }).flatMap { [$0.home, $0.away] }) {
            crests[club.id] = await crest(of: club)
        }
        return TeamWeek(team: team, standing: standing, current: current, fixtures: fixtures,
                        recent: matches.filter(\.isFinished).suffix(5).map { $0.result(for: teamID) }, crests: crests)
    }

    private static func crest(of team: Team) async -> CGImage? {
        guard let url = team.logo, let (data, _) = try? await URLSession.shared.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 112,
        ] as CFDictionary)
    }
}
