import Foundation
import Testing
@testable import FootballScores

@MainActor
struct WordsTests {
    private let hull = Team(id: "1", name: "Hull City", shortName: "Hull", abbreviation: "HUL", logo: nil)
    private let spurs = Team(id: "2", name: "Tottenham Hotspur", shortName: "Spurs", abbreviation: "TOT", logo: nil)

    private func match(_ home: Int, _ away: Int, _ events: [(MatchEvent.Kind, String, String, String)]) -> Match {
        Match(id: "m", league: .premierLeague, kickoff: .now, home: hull, away: spurs, homeScore: home, awayScore: away,
              shootout: nil, phase: .finished(label: "FT"), venue: nil,
              events: events.enumerated().map { MatchEvent(id: $0, kind: $1.0, minute: $1.1, player: $1.2, teamID: $1.3) })
    }

    // Sentences Apple's AI really wrote while this was being built.

    @Test func inventedDetailsAreRejected() {
        let brief = match(2, 0, [(.ownGoal, "10'", "Antonín Kinsky", "1"), (.goal, "21'", "Oliver McBurnie", "1")]).recapBrief
        #expect(brief.problem(in: "Hull won 2–0 at home to Spurs, with Antonín Kinsky scoring an own goal in the first minute.") != nil)
        #expect(brief.problem(in: "Hull won 2–0 at home to Spurs. Antonín Kinsky scored an own goal. The visitors had a man sent off late in the game.") != nil)
        #expect(brief.problem(in: "Hull won 3–0 at home to Spurs. It began with an own goal by Antonín Kinsky.") != nil)
        #expect(brief.problem(in: "Hull won 2–0 at home to Spurs.") == "left out Kinsky")
        #expect(brief.problem(in: "Hull won 2–0 at home to Spurs, and it began with an own goal by Antonín Kinsky.") == nil)
    }

    @Test func minutesStayWithTheirPlayers() {
        let brief = match(2, 1, [(.goal, "12'", "A Smith", "2"), (.goal, "60'", "B Jones", "1"), (.goal, "88'", "B Jones", "1")]).recapBrief
        #expect(brief.plain == "Hull won 2–1 at home to Spurs. A Smith put Spurs ahead in the 12th minute. Hull came from behind to win. B Jones scored twice for Hull. B Jones scored the winner in the 88th minute.")
        #expect(brief.problem(in: brief.plain.replacingOccurrences(of: "12th", with: "88th")) != nil)
    }

    @Test func missingGoalsLeaveOnlyTheResult() {
        let brief = match(2, 1, [(.goal, "60'", "B Jones", "1")]).recapBrief
        #expect(brief.plain == "Hull won 2–1 at home to Spurs.")
        #expect(brief.instructions.isEmpty)
        #expect(match(0, 0, []).recapBrief.plain == "Hull and Spurs drew 0–0.")
    }

    @Test func watchingAdviceGivesNothingAway() {
        let brief = match(2, 1, [(.goal, "12'", "A Smith", "2"), (.goal, "60'", "B Jones", "1"), (.goal, "88'", "B Jones", "1")]).watchBrief(nil)
        for text in [brief.facts, brief.plain] {
            for giveaway in ["Hull", "Spurs", "Smith", "Jones", "2", "1"] { #expect(!text.contains(giveaway)) }
        }
        #expect(brief.problem(in: "A great comeback with plenty of goals.") != nil)
        #expect(brief.problem(in: "Expect 3 goals.") != nil)
        #expect(brief.problem(in: "Expect plenty of goals and a tense finish.") == nil)
    }

    // MARK: Hidden scores and questions

    private func sampleStore(_ defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!) async -> ScoreStore {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: defaults)
        await store.refreshAll()
        return store
    }

    @Test func hiddenScoresAreNeverSpoken() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = await sampleStore(defaults)
        let done = try #require(store.todaysMatches.first { $0.isFinished })
        store.hidesScores = true
        #expect(store.hides(done))
        #expect(!store.spoken(done).contains { $0.isNumber })
        #expect(store.spokenForm(of: done.home.id).contains("hidden"))
        #expect(store.liveMatches.allSatisfy { !store.hides($0) })
        store.showScore(of: done)
        #expect(!store.hides(done))
        #expect(ScoreStore(provider: SampleScoreProvider(), defaults: defaults).hidesScores)
    }

    @Test func questionsFindTheRightMatches() async throws {
        let store = await sampleStore()
        let done = try #require(store.todaysMatches.first { $0.isFinished })
        // The model wrongly adding "tomorrow" is ignored, because the question doesn't say it.
        func ask(_ text: String, _ asked: Question) -> Answer? { store.understand(text, asked).map { store.answer(text, $0) } }
        let results = try #require(ask("\(done.home.shortName) results", Question(teams: [done.home.shortName], topic: .results, when: .tomorrow)))
        #expect(results.matches.contains(done))
        #expect(results.matches.allSatisfy { ($0.isFinished || $0.isLive) && $0.involves([done.home.id]) })
        #expect(ask("Nowhere Town results", Question(teams: ["Nowhere Town"], topic: .results, when: .anyTime)) == nil)
        #expect(ask("who will win the league", Question(teams: [], topic: .somethingElse, when: .anyTime))?.context == nil)
        #expect(Set(ask("what's on now", Question(teams: [], topic: .live, when: .today))?.matches ?? []) == Set(store.liveMatches))
    }

    @Test func anEmptyQuestionIsIgnored() async {
        let store = await sampleStore()
        store.ask("  ")
        #expect(store.asked == nil && !store.isAsking)
        store.ask("live matches")
        #expect(store.asked != nil && store.isAsking)
        store.windowChanged(isVisible: false, isClosed: true)
        #expect(!store.isAsking)
    }
}
