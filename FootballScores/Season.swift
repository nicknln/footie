import Foundation

/// A team's league season so far, worked out from the table and every result.
struct Season {
    struct Point: Identifiable {
        /// 1 for the team's first match of the season.
        let number: Int
        let match: Match
        let rank: Int
        let result: MatchResult
        var id: Int { number }
    }
    struct Record {
        var won = 0, drawn = 0, lost = 0
        var played: Int { won + drawn + lost }
    }

    let standing: Standing
    /// The team's position after each match, or empty if any results are missing.
    let points: [Point]
    private var team: Team { standing.team }
    private var results: [Match] { points.map(\.match) }

    /// Takes every finished match in the league, not only this team's.
    init?(teamID: Team.ID, matches: [Match], table: [Standing], calendar: Calendar = .current) {
        guard let standing = table.first(where: { $0.id == teamID }), standing.played > 0 else { return nil }
        self.standing = standing
        let finished = matches.filter(\.isFinished).sorted { $0.kickoff < $1.kickoff }
        guard finished.count(where: { $0.involves([teamID]) }) >= standing.played else { points = []; return }

        var totals: [Team.ID: (points: Int, difference: Int, goals: Int)] = [:]
        func add(_ match: Match) {
            for id in [match.home.id, match.away.id] {
                let score = match.score(for: id), old = totals[id] ?? (0, 0, 0)
                totals[id] = (old.points + (score.own > score.other ? 3 : score.own == score.other ? 1 : 0),
                              old.difference + score.own - score.other, old.goals + score.own)
            }
        }
        // Points taken off or given by the league count from the start.
        finished.forEach(add)
        var adjusted: [Team.ID: (points: Int, difference: Int, goals: Int)] = [:]
        for line in table where finished.count(where: { $0.involves([line.id]) }) == line.played {
            adjusted[line.id] = (line.points - (totals[line.id]?.points ?? 0), 0, 0)
        }
        totals = adjusted

        var points: [Point] = []
        for (_, day) in Dictionary(grouping: finished, by: { calendar.startOfDay(for: $0.kickoff) }).sorted(by: { $0.key < $1.key }) {
            day.forEach(add)
            guard let match = day.first(where: { $0.involves([teamID]) }) else { continue }
            let own = totals[teamID] ?? (0, 0, 0)
            let above = table.count { line in
                let other = totals[line.id] ?? (0, 0, 0)
                return line.id != teamID && (other.points, other.difference, other.goals, standing.team.name) > (own.points, own.difference, own.goals, line.team.name)
            }
            points.append(Point(number: points.count + 1, match: match, rank: above + 1, result: match.result(for: teamID)))
        }
        // The last one is today's real position, which may use the league's own rules for level teams.
        if let last = points.popLast() { points.append(Point(number: last.number, match: last.match, rank: standing.rank, result: last.result)) }
        self.points = points
    }

    func record(atHome: Bool) -> Record {
        points.filter { ($0.match.home.id == team.id) == atHome }.reduce(into: Record()) { record, point in
            switch point.result {
            case .win: record.won += 1
            case .draw: record.drawn += 1
            case .loss: record.lost += 1
            }
        }
    }

    /// The team's scorers, most goals first.
    var scorers: [(name: String, goals: Int)] {
        let goals = results.flatMap(\.events).filter { $0.teamID == team.id && ($0.kind == .goal || $0.kind == .penalty) }.compactMap(\.player)
        return Dictionary(grouping: goals) { $0 }.map { ($0.key, $0.value.count) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
    }

    var goalsAgainst: Int { standing.goalsFor - standing.goalDifference }
    var cleanSheets: Int { results.count { $0.score(for: team.id).other == 0 } }
    var biggestWin: Match? { extreme(.win) }
    var heaviestDefeat: Match? { extreme(.loss) }

    /// The widest margin, then the most goals, then the most recent.
    private func extreme(_ result: MatchResult) -> Match? {
        points.filter { $0.result == result }.map(\.match).max { a, b in
            (abs(a.homeScore - a.awayScore), a.homeScore + a.awayScore) <= (abs(b.homeScore - b.awayScore), b.homeScore + b.awayScore)
        }
    }

    /// The players with the most league goals, or nil if the feed has left any goals out.
    var topScorers: (names: [String], goals: Int)? {
        let goals = results.flatMap { $0.events.filter { [.goal, .penalty, .ownGoal].contains($0.kind) && $0.teamID == team.id } }
        guard goals.count == standing.goalsFor else { return nil }
        let counts = Dictionary(goals.filter { $0.kind != .ownGoal }.compactMap(\.player).map { ($0, 1) }, uniquingKeysWith: +)
        guard let most = counts.values.max() else { return nil }
        return (counts.filter { $0.value == most }.keys.sorted(), most)
    }

    /// "Fulham are 17th after 16 matches, with 2 wins, 7 draws and 7 defeats. They haven't won in 6 matches."
    @MainActor var summary: String {
        func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number == 0 ? "no" : "\(number)") \(number == 1 ? one : many)" }
        var text = "\(team.shortName) are \(standing.rank.ordinal) after \(count(standing.played, "match", "matches")), with "
            + "\(count(standing.won, "win", "wins")), \(count(standing.drawn, "draw", "draws")) and \(count(standing.lost, "defeat", "defeats")). "
            + "They've scored \(count(standing.goalsFor, "goal", "goals")) and let in \(goalsAgainst)."
        if let run { text += " \(run)" }
        if let top = topScorers, top.goals > 1 {
            text += top.names.count == 1 ? " \(top.names[0]) is their top scorer with \(top.goals)."
                : top.names.count == 2 ? " \(top.names[0]) and \(top.names[1]) are their top scorers with \(top.goals) each." : ""
        }
        return text
    }

    /// The most telling current run of three matches or more.
    private var run: String? {
        func length(_ matches: (MatchResult) -> Bool) -> Int { points.reversed().prefix { matches($0.result) }.count }
        let wins = length { $0 == .win }, losses = length { $0 == .loss }, unbeaten = length { $0 != .loss }, winless = length { $0 != .win }
        if wins >= 3 { return "They've won their last \(wins)." }
        if losses >= 3 { return "They've lost their last \(losses)." }
        if unbeaten >= 3, unbeaten >= winless { return "They're unbeaten in \(unbeaten)." }
        return winless >= 3 ? "They haven't won in \(winless) matches." : nil
    }
}
