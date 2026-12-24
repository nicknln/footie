import Foundation
import Testing
@testable import FootballScores

@MainActor
struct WeekTests {
    private func team(_ id: String) -> Team { Team(id: id, name: "Team \(id)", shortName: id, abbreviation: id, logo: nil) }
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func match(_ home: String, _ score: (Int, Int), _ away: String, daysAgo: Double = 0, finished: Bool = true, events: [MatchEvent] = []) -> Match {
        Match(id: "\(home)\(away)\(daysAgo)", league: .premierLeague, kickoff: now.addingTimeInterval(-daysAgo * 86400), home: team(home), away: team(away),
              homeScore: score.0, awayScore: score.1, shootout: nil, phase: finished ? .finished(label: "FT") : .live(clock: "50'"), venue: nil, events: events)
    }
    private func line(_ id: String, _ rank: Int, _ points: Int, _ difference: Int, _ goals: Int) -> Standing {
        Standing(team: team(id), rank: rank, played: 10, goalDifference: difference, points: points, goalsFor: goals)
    }

    @Test func lastWeeksPlacesComeFromUndoingTheResults() throws {
        // Before: B 20, A 19, C 18, D 10.
        let table = [line("A", 1, 22, 8, 20), line("B", 2, 20, 5, 15), line("C", 3, 19, 4, 12), line("D", 4, 11, -9, 5)]
        let matches = [match("D", (5, 0), "A", daysAgo: 9), match("C", (1, 1), "D", daysAgo: 2), match("A", (3, 0), "B")]
        let week = try #require(Week(matches: matches, table: table))
        #expect(week.matches.count == 2)
        #expect(week.moves.map(\.before) == [2, 1, 3, 4])
        #expect(week.moves.map(\.pointsGained) == [3, 0, 1, 1])
        #expect(week.climbers.map(\.id) == ["A"])
        #expect(week.fallers.map(\.id) == ["B"])
        #expect(week.headline == "A go 2 points clear")
    }

    @Test func everyPlaceIsUsedOnce() throws {
        let table = (1...6).map { line("\($0)", $0, 10, 0, 5) }
        let week = try #require(Week(matches: [match("1", (0, 0), "2"), match("3", (2, 1), "4")], table: table))
        #expect(week.moves.map(\.before).sorted() == Array(1...6))
    }

    @Test func twoMatchesInAWeekBothCount() throws {
        let week = try #require(Week(matches: [match("A", (1, 0), "B", daysAgo: 4), match("B", (0, 2), "A")], table: [line("A", 1, 6, 3, 3), line("B", 2, 0, -3, 0)]))
        #expect(week.moves[0].pointsGained == 6)
        #expect(week.biggestWin?.awayScore == 2)
    }

    @Test func liveMatchesWaitUntilFullTime() {
        #expect(Week(matches: [match("A", (1, 0), "B", finished: false)], table: [line("A", 1, 0, 0, 0), line("B", 2, 0, 0, 0)]) == nil)
    }

    @Test func inventedSummariesAreRejected() throws {
        let table = [line("Leeds", 1, 22, 8, 20), line("Hull", 2, 20, 5, 15)]
        let brief = try #require(Week(matches: [match("Leeds", (3, 0), "Hull")], table: table)).summaryBrief
        #expect(brief.problem(in: brief.plain) == nil)
        #expect(brief.problem(in: brief.plain + " Leeds were thrilling.") != nil)
        #expect(brief.problem(in: brief.plain.replacingOccurrences(of: "3–0", with: "4–0")) != nil)
    }
}
