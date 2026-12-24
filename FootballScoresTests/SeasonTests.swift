import Foundation
import Testing
@testable import FootballScores

@MainActor
struct SeasonTests {
    private func team(_ id: String) -> Team { Team(id: id, name: "Team \(id)", shortName: id, abbreviation: id, logo: nil) }
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func match(_ day: Double, _ home: String, _ score: (Int, Int), _ away: String, scorers: [(String, String)] = []) -> Match {
        Match(id: "\(home)\(away)\(day)", league: .premierLeague, kickoff: start.addingTimeInterval(day * 86400), home: team(home), away: team(away),
              homeScore: score.0, awayScore: score.1, shootout: nil, phase: .finished(label: "FT"), venue: nil,
              events: scorers.enumerated().map { MatchEvent(id: $0, kind: .goal, minute: "10'", player: $1.0, teamID: $1.1) })
    }
    private func line(_ id: String, _ rank: Int, _ record: (Int, Int, Int), _ goals: (Int, Int), off: Int = 0) -> Standing {
        Standing(team: team(id), rank: rank, played: record.0 + record.1 + record.2, goalDifference: goals.0 - goals.1,
                 points: record.0 * 3 + record.1 - off, won: record.0, drawn: record.1, lost: record.2, goalsFor: goals.0)
    }

    private var matches: [Match] {
        [match(0, "A", (0, 2), "B", scorers: [("X", "B"), ("Y", "B")]), match(0, "C", (1, 0), "D"),
         match(7, "A", (3, 0), "C", scorers: [("Z", "A"), ("Z", "A"), ("W", "A")]), match(7, "B", (1, 1), "D"),
         match(14, "D", (0, 1), "A", scorers: [("Z", "A")]), match(14, "B", (0, 0), "C")]
    }
    private var table: [Standing] {
        [line("A", 1, (2, 0, 1), (4, 2)), line("B", 2, (1, 2, 0), (3, 1)), line("C", 3, (1, 1, 1), (1, 3)), line("D", 4, (0, 1, 2), (1, 3))]
    }

    @Test func positionsFollowEveryResult() throws {
        let season = try #require(Season(teamID: "A", matches: matches.shuffled(), table: table))
        #expect(season.points.map(\.rank) == [4, 2, 1])
        #expect(season.points.map(\.result) == [.loss, .win, .win])
        #expect(season.record(atHome: true).won == 1 && season.record(atHome: true).lost == 1)
        #expect(season.record(atHome: false).won == 1)
        #expect(season.cleanSheets == 2)
        #expect(season.biggestWin?.homeScore == 3)
        #expect(season.heaviestDefeat?.awayScore == 2)
        #expect(season.topScorers?.names == ["Z"])
        #expect(season.summary == "A are 1st after 3 matches, with 2 wins, no draws and 1 defeat. They've scored 4 goals and let in 2. Z is their top scorer with 3.")
    }

    @Test func aMissingResultMeansNoNumbers() throws {
        let season = try #require(Season(teamID: "A", matches: Array(matches.dropFirst()), table: table))
        #expect(season.points.isEmpty)
        #expect(season.summary.hasPrefix("A are 1st after 3 matches"))
    }

    @Test func theGapToTheTeamsAroundIsDescribed() {
        func place(_ all: [Int], _ index: Int, safe: Int? = 4) -> String {
            let table = all.enumerated().map { line("T\($0 + 1)", $0 + 1, ($1 / 3, $1 % 3, 0), (0, 0)) }
            return table[index].place(in: table, lastSafeRank: safe)
        }
        let spread = [20, 14, 9, 8, 7, 7]
        #expect(place(spread, 0) == "6 points clear at the top")
        #expect(place(spread, 1) == "6 points behind T1 at the top")
        #expect(place(spread, 3) == "1 point above the relegation places")
        #expect(place(spread, 4) == "In the relegation places, 1 point from safety")
        #expect(place(spread, 5, safe: nil) == "13 points behind T1 at the top")
        let level = [9, 9, 5, 5, 5, 5]
        #expect(place(level, 0) == "Top, level on points with T2")
        #expect(place(level, 1) == "Level on points with T1 at the top")
        #expect(place(level, 3) == "Outside the relegation places, but level on points")
        #expect(place(level, 4) == "In the relegation places, level on points with safety")
    }

    @Test func fiveTeamsShowWhereverTheTeamIs() {
        let table = (1...8).map { line("T\($0)", $0, (0, 0, 0), (0, 0)) }
        func ranks(_ index: Int) -> [Int] { table[index].neighbours(in: table).map(\.rank) }
        #expect(ranks(0) == [1, 2, 3, 4, 5])
        #expect(ranks(4) == [3, 4, 5, 6, 7])
        #expect(ranks(7) == [4, 5, 6, 7, 8])
        #expect(table[2].neighbours(in: Array(table.prefix(3))).map(\.rank) == [1, 2, 3])
    }

    @Test func pointsDeductionsCountFromTheStart() throws {
        let deducted = table.map { $0.id == "B" ? line("B", 4, (1, 2, 0), (3, 1), off: 6) : $0 }
        let season = try #require(Season(teamID: "B", matches: matches, table: deducted))
        #expect(season.points.map(\.rank) == [4, 4, 4])
    }

    @Test func runsAreDescribed() throws {
        let season = try #require(Season(teamID: "B", matches: matches, table: table))
        #expect(season.summary.contains("They're unbeaten in 3."))
    }

    @Test func earlierMonthsStopWhereTheTimelineStarts() throws {
        let calendar = Calendar.current
        func months(_ year: Int, _ month: Int) throws -> [Int] {
            ScoreStore.seasonMonths(before: try #require(calendar.date(from: DateComponents(year: year, month: month, day: 23))), calendar: calendar)
                .map { calendar.component(.month, from: $0) }
        }
        #expect(try months(2026, 12) == [8, 9, 10])
        #expect(try months(2027, 2) == [8, 9, 10, 11, 12])
        #expect(try months(2026, 9) == [])
        #expect(try months(2027, 5) == [8, 9, 10, 11, 12, 1, 2, 3])
    }
}
