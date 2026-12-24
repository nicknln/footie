import Foundation

/// What happened in a league's latest week of matches, all worked out from its results and table.
struct Week {
    struct Move: Identifiable {
        let team: Team
        let before: Int
        let now: Standing
        let results: [Match]
        var id: Team.ID { team.id }
        /// Places gained, or lost if negative.
        var change: Int { before - now.rank }
        var pointsGained: Int {
            results.reduce(0) { $0 + ($1.result(for: id) == .win ? 3 : $1.result(for: id) == .draw ? 1 : 0) }
        }
    }
    struct SendingOff: Identifiable {
        let match: Match
        let event: MatchEvent
        var id: String { "\(match.id)-\(event.id)" }
        var team: Team { event.teamID == match.home.id ? match.home : match.away }
    }

    let matches: [Match]
    let moves: [Move]

    /// The seven days up to the last finished match.
    init?(matches all: [Match], table: [Standing], calendar: Calendar = .current) {
        let finished = all.filter(\.isFinished)
        guard let last = finished.last, !table.isEmpty,
              let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: last.kickoff)) else { return nil }
        let week = finished.filter { $0.kickoff >= start }
        // The feed only has today's table, so take the week's results back out of it.
        let earlier = table.map { line -> (id: Team.ID, points: Int, difference: Int, goals: Int, name: String) in
            var points = line.points, difference = line.goalDifference, goals = line.goalsFor
            for match in week where match.involves([line.id]) {
                let score = match.score(for: line.id)
                points -= score.own > score.other ? 3 : score.own == score.other ? 1 : 0
                difference -= score.own - score.other
                goals -= score.own
            }
            return (line.id, points, difference, goals, line.team.name)
        }
        .sorted { ($1.points, $1.difference, $1.goals, $0.name) < ($0.points, $0.difference, $0.goals, $1.name) }
        let ranks = Dictionary(uniqueKeysWithValues: earlier.enumerated().map { ($1.id, $0 + 1) })
        matches = week
        moves = table.sorted { $0.rank < $1.rank }.map { line in
            Move(team: line.team, before: ranks[line.id] ?? line.rank, now: line, results: week.filter { $0.involves([line.id]) })
        }
    }

    var climbers: [Move] { Array(moves.filter { $0.change > 0 }.sorted { ($1.change, $0.now.rank) < ($0.change, $1.now.rank) }.prefix(3)) }
    var fallers: [Move] { Array(moves.filter { $0.change < 0 }.sorted { ($0.change, $0.now.rank) < ($1.change, $1.now.rank) }.prefix(3)) }
    var sendingsOff: [SendingOff] {
        matches.flatMap { match in match.events.filter { $0.kind == .redCard }.map { SendingOff(match: match, event: $0) } }
    }
    var biggestWin: Match? {
        matches.filter { $0.homeScore != $0.awayScore }
            .max { (abs($0.homeScore - $0.awayScore), $0.homeScore + $0.awayScore) < (abs($1.homeScore - $1.awayScore), $1.homeScore + $1.awayScore) }
    }
    var dates: String {
        guard let first = matches.first, let last = matches.last else { return "" }
        let from = Calendar.current.dateComponents([.day, .month], from: first.kickoff), to = Calendar.current.dateComponents([.day, .month], from: last.kickoff)
        let end = last.kickoff.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB")))
        if from == to { return end }
        return from.month == to.month ? "\(from.day ?? 1)–\(end)" : "\(first.kickoff.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB")))) – \(end)"
    }
    var key: String { matches.map { "\($0.id)\($0.homeScore)\($0.awayScore)" }.joined() + (moves.map { "\($0.now.points)" }.joined()) }
}

@MainActor extension Week {
    private var leadSentence: String? {
        guard moves.count > 1 else { return nil }
        let leader = moves[0], gap = leader.now.points - moves[1].now.points
        let verb = leader.before == 1 ? "stay" : "go"
        return gap == 0 ? "\(leader.team.shortName) \(verb) top on goal difference." : "\(leader.team.shortName) \(verb) top, \(gap) point\(gap == 1 ? "" : "s") ahead of \(moves[1].team.shortName)."
    }
    private var climbSentence: String? {
        climbers.first.map { "\($0.team.shortName) climbed from \($0.before.ordinal) to \($0.now.rank.ordinal)." }
    }
    private var bannedWords: [String] { ["thrilling", "dominant", "dominated", "stunning", "crisis", "title", "champions", "relegated", "relegation", "injury", "despite", "pressure"] }

    /// Written by the app, because the AI's headlines come out in lower case and lose the detail.
    var headline: String {
        let gap = moves.count > 1 ? moves[0].now.points - moves[1].now.points : 0, leader = moves[0]
        var plain = gap == 0 ? "\(leader.team.shortName) top on goal difference" : "\(leader.team.shortName) \(leader.before == 1 ? "stay" : "go") \(gap) point\(gap == 1 ? "" : "s") clear"
        if let climber = climbers.first(where: { $0.id != leader.id }) { plain += " as \(climber.team.shortName) climb to \(climber.now.rank.ordinal)" }
        return plain
    }

    var summaryBrief: Brief {
        var facts = [leadSentence].compactMap(\.self)
        if let match = biggestWin { facts.append("The biggest win was \(match.winner?.shortName ?? ""): \(match.resultSentence)".replacingOccurrences(of: "\(match.winner?.shortName ?? ""): \(match.winner?.shortName ?? "") won", with: "\(match.winner?.shortName ?? "")'s")) }
        if let climbSentence { facts.append(climbSentence) }
        if let faller = fallers.first { facts.append("\(faller.team.shortName) dropped from \(faller.before.ordinal) to \(faller.now.rank.ordinal).") }
        let plain = facts.joined(separator: " ")
        return Brief(
            instructions: """
                Join these sentences about a week of football into two or three that flow naturally, in British English. \
                Keep every name, score and position. Change the wording only to join them up. Add nothing: no opinions and no reasons.
                """,
            facts: plain, plain: plain, banned: bannedWords,
            required: [climbers.first?.team.shortName, fallers.first?.team.shortName, biggestWin?.winner?.shortName].compactMap(\.self),
            joiningWords: ["a", "an", "the", "and", "but", "with", "while", "as", "then", "to", "for", "in", "of", "by", "from", "who", "when", "their", "they", "was", "were", "also", "both", "it", "at", "on", "win", "victory", "against", "having", "after",
                           "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "meanwhile", "summit", "secured", "securing", "triumph", "sit", "sits", "top", "slipping", "slipped", "slid", "moving", "rising", "falling", "remained", "stayed", "points", "point", "earned", "recorded", "biggest", "are", "is", "has", "have", "ahead", "behind", "out", "largest", "climbing", "climb", "rose", "moved", "move", "up", "down", "fell", "slipped", "dropping", "falling", "remain", "staying", "lead", "leading", "table", "week", "came", "home", "away", "over", "place", "clear", "s"],
            isProse: true, maxSentences: 4, maxLength: 420)
    }

    /// How one followed team got on, in the app's own words.
    func sentence(about teamID: Team.ID) -> String? {
        guard let move = moves.first(where: { $0.id == teamID }), let match = move.results.last else { return nil }
        let place = move.change > 0 ? "\(move.team.shortName) climbed from \(move.before.ordinal) to \(move.now.rank.ordinal)."
            : move.change < 0 ? "\(move.team.shortName) slipped from \(move.before.ordinal) to \(move.now.rank.ordinal)."
            : "\(move.team.shortName) stayed \(move.now.rank.ordinal)."
        return "\(match.resultSentence) \(place)"
    }
}
