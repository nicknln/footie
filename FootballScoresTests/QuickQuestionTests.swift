import Foundation
import Testing
@testable import FootballScores

@MainActor
struct QuickQuestionTests {
    @Test func answersMatchTheScores() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        let live = try #require(store.liveMatches.first)
        #expect(store.answer(.lastMatch(live.home)).match == live)
        #expect(QuickQuestion.lastMatch(live.home).title(in: store).hasPrefix("How are"))
        let done = try #require(store.todaysMatches.first { $0.isFinished })
        let latest = try #require(store.results(of: done.home.id).last)
        #expect(store.answer(.lastMatch(done.home)).words.hasPrefix(latest.resultSentence))
        let coming = try #require(League.allCases.flatMap { store.matches(in: $0) }.first { $0.phase == .scheduled && $0.kickoff > .now })
        let next = try #require(store.nextMatch(of: coming.away.id))
        #expect(store.answer(.nextMatch(coming.away)).match == next)
        #expect(store.answer(.kickoff(coming.away)).words.contains(next.kickoff.formatted(date: .omitted, time: .shortened)))
    }

    @Test func unknownTeamsStillGetAnAnswer() {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let team = Team(id: "none", name: "Nowhere", shortName: "Nowhere", abbreviation: "NOW", logo: nil)
        for question in QuickQuestion.about(team) + QuickQuestion.about(League.laLiga) {
            #expect(!store.answer(question).words.isEmpty && store.answer(question).match == nil)
        }
    }

    /// In a small window, showing a match has to bring back the timeline.
    @Test func matchesReplaceTheWeek() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        store.show(.league(.laLiga))
        store.showWeek()
        #expect(store.page == .timeline && store.showsWeek)
        store.reveal(matchID: try #require(store.liveMatches.first).id)
        #expect(!store.showsWeek)
        store.showWeek()
        store.jumpToNow()
        #expect(!store.showsWeek)
    }
}
