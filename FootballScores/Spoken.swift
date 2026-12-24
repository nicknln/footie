import Foundation

// What VoiceOver says. On screen, layout and colour show which side a number or goal belongs to,
// so these sentences name the team instead.

extension Match {
    /// "Fulham 2, Brighton 1, live, 67 minutes"
    var spoken: String {
        let score = "\(home.name) \(homeScore), \(away.name) \(awayScore)"
        return switch phase {
        case .scheduled: "\(home.name)\(isNeutral ? "" : " at home") against \(away.name), \(statusText)"
        case .live(let clock): "\(score), live, \(Self.spokenClock(clock))"
        case .finished(let label): "\(score), \(label == "FT" ? "full time" : label)"
        case .disrupted(let label): "\(home.name) against \(away.name), \(label)"
        }
    }

    /// "Fulham against Brighton, score hidden"
    var spokenWithoutScore: String { "\(home.name) against \(away.name), score hidden" }

    /// "45'+2'" becomes "45 plus 2 minutes", and "HT" becomes "half time".
    static func spokenClock(_ clock: String) -> String {
        if clock == "HT" { return "half time" }
        guard clock.contains("'") else { return clock }
        let minutes = clock.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "+", with: " plus ")
        return "\(minutes) \(minutes == "1" ? "minute" : "minutes")"
    }

    func team(of event: MatchEvent) -> Team { event.teamID == home.id ? home : away }

    /// "Goal for Fulham, Raúl Jiménez, penalty, 38 minutes"
    func spoken(_ event: MatchEvent) -> String {
        let team = team(of: event).name
        let what = switch event.kind {
        case .goal, .penalty: "Goal for \(team)"
        case .ownGoal: "Own goal, counts for \(team)"
        case .yellowCard: "Yellow card for \(team)"
        case .redCard: "Red card for \(team)"
        }
        return [what, event.player, event.kind == .penalty ? "penalty" : nil, Self.spokenClock(event.minute)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension Standing {
    /// "17th, Fulham, 13 points, played 16, goal difference minus 8"
    @MainActor func spoken(in league: League) -> String {
        let difference = goalDifference < 0 ? "minus \(-goalDifference)" : "\(goalDifference)"
        let goesDown = league.lastSafeRank.map { rank > $0 } ?? false
        return "\(rank.ordinal), \(team.name), \(points) points, played \(played), goal difference \(difference)"
            + (goesDown ? ", in the relegation places" : "")
    }
}
