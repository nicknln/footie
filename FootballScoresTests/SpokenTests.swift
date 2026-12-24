import Foundation
import Testing
@testable import FootballScores

@MainActor
struct SpokenTests {
    private let fulham = Team(id: "370", name: "Fulham", shortName: "Fulham", abbreviation: "FUL", logo: nil)
    private let brighton = Team(id: "331", name: "Brighton & Hove Albion", shortName: "Brighton", abbreviation: "BHA", logo: nil)

    private func match(_ phase: Match.Phase) -> Match {
        Match(id: "1", league: .premierLeague, kickoff: .now, home: fulham, away: brighton, homeScore: 2, awayScore: 1,
              shootout: nil, phase: phase, venue: nil, events: [])
    }

    @Test func scoresNameTheTeams() {
        #expect(match(.live(clock: "67'")).spoken == "Fulham 2, Brighton & Hove Albion 1, live, 67 minutes")
        #expect(match(.finished(label: "FT")).spoken == "Fulham 2, Brighton & Hove Albion 1, full time")
        #expect(match(.disrupted(label: "Postponed")).spoken == "Fulham against Brighton & Hove Albion, Postponed")
    }

    @Test func upcomingMatchesSayWhoIsAtHome() {
        var final = match(.scheduled)
        #expect(final.spoken.hasPrefix("Fulham at home against Brighton & Hove Albion"))
        final.isNeutral = true
        #expect(final.spoken.hasPrefix("Fulham against Brighton & Hove Albion"))
    }

    @Test func clocksAreReadInFull() {
        #expect(Match.spokenClock("45'+2'") == "45 plus 2 minutes")
        #expect(Match.spokenClock("1'") == "1 minute")
        #expect(Match.spokenClock("HT") == "half time")
    }

    @Test func eventsSayWhoseTheyAre() {
        let penalty = MatchEvent(id: 1, kind: .penalty, minute: "38'", player: "Raúl Jiménez", teamID: "370")
        let red = MatchEvent(id: 2, kind: .redCard, minute: "55'", player: nil, teamID: "331")
        let own = MatchEvent(id: 3, kind: .ownGoal, minute: "60'", player: "A Player", teamID: "370")
        #expect(match(.live(clock: "67'")).spoken(penalty) == "Goal for Fulham, Raúl Jiménez, penalty, 38 minutes")
        #expect(match(.live(clock: "67'")).spoken(red) == "Red card for Brighton & Hove Albion, 55 minutes")
        #expect(match(.live(clock: "67'")).spoken(own) == "Own goal, counts for Fulham, A Player, 60 minutes")
    }

    @Test func tableRowsExplainTheirNumbers() {
        let safe = Standing(team: fulham, rank: 17, played: 16, goalDifference: -8, points: 13)
        let down = Standing(team: fulham, rank: 18, played: 16, goalDifference: 2, points: 12)
        #expect(safe.spoken(in: .premierLeague) == "17th, Fulham, 13 points, played 16, goal difference minus 8")
        #expect(down.spoken(in: .premierLeague).hasSuffix("goal difference 2, in the relegation places"))
        #expect(!down.spoken(in: .championsLeague).contains("relegation"))
    }

    @Test func zoomStaysWithinItsSteps() {
        #expect(Zoom.larger(than: 1) == 1.1)
        #expect(Zoom.larger(than: 2) == 2)
        #expect(Zoom.smaller(than: 1.25) == 1.1)
        #expect(Zoom.smaller(than: 1) == 1)
        #expect(Zoom.fitting(2, width: 1300) == 2)
        #expect(Zoom.fitting(2, width: 680) == 1.1)
        #expect(Zoom.fitting(1.25, width: 300) == 1)
    }
}
