import Foundation

/// Competitions shown in the app, in display order. Raw values are the feed's league codes.
enum League: String, CaseIterable, Identifiable, Sendable {
    case premierLeague = "eng.1"
    case championship = "eng.2"
    case laLiga = "esp.1"
    case championsLeague = "uefa.champions"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .premierLeague: "Premier League"
        case .championship: "Championship"
        case .laLiga: "La Liga"
        case .championsLeague: "Champions League"
        }
    }
}

struct Team: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let abbreviation: String
    let logo: URL?
}

struct MatchEvent: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        case goal, penalty, ownGoal, yellowCard, redCard
    }

    let id: Int
    let kind: Kind
    let minute: String
    let player: String?
    /// The side the event counts for. An own goal belongs to the side that gained the goal.
    let teamID: String
}

struct Match: Hashable, Identifiable, Sendable {
    enum Phase: Hashable, Sendable {
        case scheduled
        case live(clock: String)
        case finished(label: String)
        /// Postponed, abandoned or cancelled.
        case disrupted(label: String)
    }

    let id: String
    let league: League
    let kickoff: Date
    let home: Team
    let away: Team
    let homeScore: Int
    let awayScore: Int
    let shootout: String?
    let phase: Phase
    let venue: String?
    let events: [MatchEvent]
    /// A final on neither team's ground, where "home" and "away" mean nothing.
    var isNeutral = false

    var isLive: Bool {
        if case .live = phase { true } else { false }
    }

    var hasScore: Bool {
        switch phase {
        case .live, .finished: true
        case .scheduled, .disrupted: false
        }
    }

    var statusText: String {
        switch phase {
        case .scheduled: kickoff.formatted(date: .omitted, time: .shortened)
        case .live(let clock): clock
        case .finished(let label), .disrupted(let label): label
        }
    }

    func involves(_ teamIDs: Set<String>) -> Bool {
        teamIDs.contains(home.id) || teamIDs.contains(away.id)
    }
}

/// One team's line in a league table.
struct Standing: Identifiable, Hashable, Sendable {
    let team: Team
    let rank: Int
    let played: Int
    let goalDifference: Int
    let points: Int
    var won = 0
    var drawn = 0
    var lost = 0
    var goalsFor = 0

    var id: Team.ID { team.id }
}

enum MatchResult: String, Sendable {
    case win = "W", draw = "D", loss = "L"
}

extension League {
    /// The last safe place, or nil where nobody goes down.
    var lastSafeRank: Int? {
        switch self {
        case .premierLeague, .laLiga: 17
        case .championship: 21
        case .championsLeague: nil
        }
    }
}

extension Match {
    var isHalfTime: Bool { phase == .live(clock: "HT") }

    var isFinished: Bool {
        if case .finished = phase { true } else { false }
    }

    func opponent(of teamID: Team.ID) -> Team { home.id == teamID ? away : home }

    /// The score with the given team's goals first.
    func score(for teamID: Team.ID) -> (own: Int, other: Int) {
        home.id == teamID ? (homeScore, awayScore) : (awayScore, homeScore)
    }

    func result(for teamID: Team.ID) -> MatchResult {
        let score = score(for: teamID)
        return score.own > score.other ? .win : score.own < score.other ? .loss : .draw
    }
}
