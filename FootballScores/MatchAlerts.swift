import Foundation

enum AlertKind: String, CaseIterable, Identifiable, Sendable {
    case kickoff, goal, fullTime

    var id: Self { self }

    var name: String {
        switch self {
        case .kickoff: "Kick-off"
        case .goal: "Goals"
        case .fullTime: "Full time"
        }
    }
}

struct MatchAlert: Equatable, Sendable {
    let kind: AlertKind
    let match: Match
    let title: String
    let body: String
    /// The teams that just scored. Empty for anything but a goal that stands.
    var scorers: [Team.ID] = []
}

/// Compares each update with the last trusted one and reports what changed.
struct AlertTracker {
    private var baseline: [Match.ID: Match] = [:]
    /// Lower scores seen once, waiting for a second update to confirm them.
    private var unconfirmedDrops: [Match.ID: [Int]] = [:]
    /// Changes found long after a match, such as when the Mac wakes days later, aren't news.
    private static let relevance: TimeInterval = 4 * 3600

    mutating func update(with matches: [Match], enabled: Set<AlertKind>, now: Date = .now) -> [MatchAlert] {
        matches.flatMap { update(with: $0, enabled: enabled, now: now) }
    }

    /// The matches that were being played in the last update and are now at half time.
    func reachedHalfTime(_ matches: [Match]) -> [Match.ID] {
        matches.filter { new in
            guard let old = baseline[new.id] else { return false }
            return new.isHalfTime && old.isLive && !old.isHalfTime
        }.map(\.id)
    }

    private mutating func update(with new: Match, enabled: Set<AlertKind>, now: Date) -> [MatchAlert] {
        guard let old = baseline[new.id] else {
            baseline[new.id] = new
            return []
        }
        // The feed can briefly serve an older copy, and interrupted matches have no reliable score.
        guard let newStage = new.stage, newStage >= (old.stage ?? 0) else { return [] }

        let dropped = new.homeScore < old.homeScore || new.awayScore < old.awayScore
        if dropped {
            let score = [new.homeScore, new.awayScore]
            guard unconfirmedDrops[new.id] == score else {
                unconfirmedDrops[new.id] = score
                return []
            }
        }
        unconfirmedDrops[new.id] = nil
        baseline[new.id] = new

        guard now.timeIntervalSince(new.kickoff) < Self.relevance else { return [] }

        let score = "\(new.home.shortName) \(new.homeScore)–\(new.awayScore) \(new.away.shortName)"
        if newStage == 2, old.stage != 2, enabled.contains(.fullTime) {
            return [MatchAlert(kind: .fullTime, match: new, title: "Full time: \(score)",
                               body: new.shootout ?? new.league.name)]
        }
        if dropped {
            guard enabled.contains(.goal) else { return [] }
            return [MatchAlert(kind: .goal, match: new, title: "Goal disallowed: \(score)", body: new.statusText)]
        }
        let scorers = [(new.home, old.homeScore, new.homeScore), (new.away, old.awayScore, new.awayScore)]
            .filter { $0.1 < $0.2 }
        if !scorers.isEmpty {
            guard enabled.contains(.goal) else { return [] }
            let details = scorers.flatMap { new.goalDetails(for: $0.0, from: $0.1, to: $0.2) }
            let title = scorers.count == 1 ? "\(scorers[0].0.shortName) goal! \(score)" : "Goals! \(score)"
            return [MatchAlert(kind: .goal, match: new, title: title,
                               body: details.isEmpty ? new.statusText : details.joined(separator: ", "),
                               scorers: scorers.map(\.0.id))]
        }
        if old.stage == 0, newStage == 1, enabled.contains(.kickoff) {
            return [MatchAlert(kind: .kickoff, match: new,
                               title: "Kick-off: \(new.home.shortName) v \(new.away.shortName)",
                               body: new.league.name)]
        }
        return []
    }
}

private extension Match {
    /// How far through the match is, or nil when it's interrupted.
    var stage: Int? {
        switch phase {
        case .scheduled: 0
        case .live: 1
        case .finished: 2
        case .disrupted: nil
        }
    }

    /// Scorers for goals `from + 1` to `to`. Empty until the feed has listed them all.
    func goalDetails(for team: Team, from: Int, to: Int) -> [String] {
        let goals = events.filter { $0.teamID == team.id && [.goal, .penalty, .ownGoal].contains($0.kind) }
        guard goals.count == to else { return [] }
        return goals[from..<to].map { goal in
            let note = goal.kind == .penalty ? " (pen)" : goal.kind == .ownGoal ? " (own goal)" : ""
            return [goal.player.map { $0 + note }, goal.minute].compactMap { $0 }.joined(separator: " ")
        }
    }
}
