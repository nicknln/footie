import Foundation

/// A question offered on This Week. The app answers these itself, from the scores and tables.
enum QuickQuestion: Hashable {
    case lastMatch(Team), nextMatch(Team), kickoff(Team), place(Team), form(Team)
    case leader(League), nextDay(League)

    static func about(_ team: Team) -> [QuickQuestion] { [.lastMatch(team), .nextMatch(team), .kickoff(team), .place(team), .form(team)] }
    static func about(_ league: League) -> [QuickQuestion] { [.leader(league), .nextDay(league)] }

    @MainActor func title(in store: ScoreStore) -> String {
        switch self {
        case .lastMatch(let team): store.liveMatch(of: team.id) == nil ? "How did \(team.shortName) play?" : "How are \(team.shortName) getting on?"
        case .nextMatch(let team): "Who do \(team.shortName) play next?"
        case .kickoff: "What time is the match?"
        case .place(let team): "Where are \(team.shortName) in the table?"
        case .form(let team): "Are \(team.shortName) in good form?"
        case .leader(let league): "Who's top of \(league.spokenName)?"
        case .nextDay(let league): "What's on next in \(league.spokenName)?"
        }
    }
}

struct QuickAnswer: Equatable {
    let words: String
    /// Shown under the words, and can be opened.
    var match: Match?
}

extension League {
    var spokenName: String { self == .laLiga ? name : "the \(name)" }
}

extension ScoreStore {
    func answer(_ question: QuickQuestion) -> QuickAnswer {
        switch question {
        case .lastMatch(let team):
            if let match = liveMatch(of: team.id) {
                let score = match.score(for: team.id), other = match.opponent(of: team.id).shortName
                let state = score.own > score.other ? "are beating" : score.own < score.other ? "are losing to" : "are level with"
                return QuickAnswer(words: "\(team.shortName) \(state) \(other).", match: match)
            }
            guard let match = results(of: team.id).last else { return QuickAnswer(words: "\(team.shortName) haven't played yet.") }
            return QuickAnswer(words: match.recapBrief.plain, match: match)
        case .nextMatch(let team):
            guard let match = nextMatch(of: team.id) else { return none(team) }
            let place = standing(of: match.opponent(of: team.id).id, in: match.league).map { ", who are \($0.rank.ordinal) in \(match.league.spokenName)" } ?? ""
            let side = match.home.id == team.id ? "at home to" : "away at"
            return QuickAnswer(words: "\(team.shortName) are \(side) \(match.opponent(of: team.id).shortName)\(place).", match: match)
        case .kickoff(let team):
            guard let match = nextMatch(of: team.id) else { return none(team) }
            let venue = match.venue.map { " at \($0)" } ?? ""
            return QuickAnswer(words: "Kick-off is at \(match.kickoff.formatted(date: .omitted, time: .shortened)) \(spokenDay(match.kickoff))\(venue).", match: match)
        case .place(let team):
            guard let league = mainLeague(of: team.id), let table = tables[league], let line = standing(of: team.id, in: league) else {
                return QuickAnswer(words: "\(team.shortName) aren't in one of the app's tables.")
            }
            let place = line.place(in: table, lastSafeRank: league.lastSafeRank)
            return QuickAnswer(words: "\(team.shortName) are \(line.rank.ordinal) in \(league.spokenName) with \(Standing.points(line.points)). \(place).")
        case .form(let team):
            let last = results(of: team.id).suffix(5).map { $0.result(for: team.id) }
            guard !last.isEmpty else { return QuickAnswer(words: "\(team.shortName) haven't played yet.") }
            let wins = last.count { $0 == .win }, draws = last.count { $0 == .draw }, losses = last.count { $0 == .loss }
            let verdict = wins * 3 + draws >= last.count * 2 ? "Yes." : wins * 3 + draws <= last.count ? "Not really." : "Mixed."
            func count(_ number: Int, _ word: String) -> String { number == 0 ? "none" : "\(number)" + word }
            return QuickAnswer(words: "\(verdict) In their last \(last.count), \(team.shortName) have won \(count(wins, "")), drawn \(count(draws, "")) and lost \(count(losses, "")).")
        case .leader(let league):
            guard let table = tables[league], let top = table.first else { return QuickAnswer(words: "The table isn't available right now.") }
            return QuickAnswer(words: "\(top.team.shortName), with \(Standing.points(top.points)) from \(top.played) matches. \(top.place(in: table, lastSafeRank: nil)).")
        case .nextDay(let league):
            let coming = matches(in: league).filter { $0.phase == .scheduled && $0.kickoff > .now }
            guard let first = coming.first else { return QuickAnswer(words: "No matches are listed yet.") }
            let count = coming.count { Calendar.current.isDate($0.kickoff, inSameDayAs: first.kickoff) }
            let time = first.kickoff.formatted(date: .omitted, time: .shortened)
            return QuickAnswer(words: count == 1 ? "One match \(spokenDay(first.kickoff)), at \(time)." : "\(count) matches \(spokenDay(first.kickoff)). The first is at \(time).", match: first)
        }
    }

    private func none(_ team: Team) -> QuickAnswer { QuickAnswer(words: "\(team.shortName) have no matches listed before the end of next month.") }

    /// "today", "tomorrow" or "on Saturday 26 December"
    func spokenDay(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day
        return days == 0 ? "today" : days == 1 ? "tomorrow" : "on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))"
    }
}
