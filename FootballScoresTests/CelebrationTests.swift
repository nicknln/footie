import Foundation
import Testing
@testable import FootballScores

@MainActor
struct CelebrationTests {
    /// One live match whose score the test sets.
    private actor OneMatch: ScoreProvider {
        private var score = (0, 0)
        func set(_ home: Int, _ away: Int) { score = (home, away) }
        private var match: Match {
            func team(_ id: String) -> Team { Team(id: id, name: id, shortName: id, abbreviation: id, logo: nil) }
            return Match(id: "m", league: .premierLeague, kickoff: .now.addingTimeInterval(-60), home: team("home"), away: team("away"),
                         homeScore: score.0, awayScore: score.1, shootout: nil, phase: .live(clock: "9'"), venue: nil, events: [])
        }
        func matches(in league: League, on day: Date) async throws -> [Match] { league == .premierLeague ? [match] : [] }
        func matches(in league: League, monthOf date: Date) async throws -> [Match] { [] }
        func table(of league: League) async throws -> [Standing] { [] }
        func leaders(of league: League) async throws -> Leaders { Leaders(scorers: [], assists: []) }
        func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
    }

    private func makeStore(_ provider: OneMatch) async throws -> ScoreStore {
        let store = ScoreStore(provider: provider, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        store.toggleFollow(try #require(store.match("m")).home)
        return store
    }

    @Test func celebratesOnlyYourTeamsNewGoals() async throws {
        let provider = OneMatch()
        await provider.set(1, 0) // Already there when the app opens.
        let store = try await makeStore(provider)
        #expect(store.celebration == nil)
        await provider.set(1, 1)
        await store.refreshAll()
        #expect(store.celebration == nil) // The other side's goal.
        await provider.set(2, 1)
        await store.refreshAll()
        #expect(store.celebration?.team.id == "home")
        try await Task.sleep(for: ScoreStore.celebrationTime + .seconds(0.5))
        #expect(store.celebration == nil)
    }

    @Test func celebratesWithNotificationsOffButNotOutOfSightOrWhenDisallowed() async throws {
        let provider = OneMatch()
        let store = try await makeStore(provider)
        store.setAlert(.goal, enabled: false)
        store.windowChanged(isVisible: false, isClosed: false)
        await provider.set(1, 0)
        await store.refreshAll()
        #expect(store.celebration == nil)
        store.windowChanged(isVisible: true, isClosed: false)
        await provider.set(0, 0)
        await store.refreshAll()
        await store.refreshAll() // A lower score counts once it's confirmed.
        #expect(store.celebration == nil)
        await provider.set(1, 0)
        await store.refreshAll()
        #expect(store.celebration != nil)
    }

    @Test func openedMatchClosesWhenLeavingTheTimeline() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        let match = try #require(store.match("sample6"))
        store.expand(match, from: .zero)
        store.open(match.home) // Coming back from a team's page finds it still open.
        #expect(store.expansion?.match.id == match.id)
        store.show(.league(.laLiga))
        #expect(store.expansion == nil)
    }

    @Test func countsDownInPlainWords() {
        func wait(_ minutes: Double) -> String { ClubHero.wait(until: Date(timeIntervalSince1970: minutes * 60), from: Date(timeIntervalSince1970: 0)) }
        #expect(wait(2 * 1440 + 180) == "In 2 days, 3 hours")
        #expect(wait(1440) == "In 1 day")
        #expect(wait(61) == "In 1 hour, 1 min")
        #expect(wait(0.4) == "In 1 min")
        #expect(wait(-1) == "Starting now")
    }
}
