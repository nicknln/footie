import Foundation
import Testing
@testable import FootballScores

@MainActor
struct WelcomeTests {
    private func store(_ defaults: UserDefaults) -> ScoreStore { ScoreStore(provider: SampleScoreProvider(), defaults: defaults) }
    private func makeDefaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

    @Test func showsUntilFinished() {
        let defaults = makeDefaults()
        let first = store(defaults)
        #expect(first.isWelcoming)
        // Following a team and then quitting halfway still brings it back.
        first.toggleFollow(Team(id: "1", name: "A", shortName: "A", abbreviation: "A", logo: nil))
        let second = store(defaults)
        #expect(second.isWelcoming)
        second.finishWelcome()
        #expect(!second.isWelcoming)
        #expect(!store(defaults).isWelcoming)
    }

    @Test func skipsPeopleAlreadySetUp() {
        let defaults = makeDefaults()
        defaults.set(["370"], forKey: "followedTeams")
        #expect(!store(defaults).isWelcoming)
    }

    @Test func leaguesAreRememberedAndNeverEmpty() {
        let defaults = makeDefaults()
        let store = store(defaults)
        #expect(store.leagues.count == League.allCases.count && !store.hasChosenLeagues)
        store.show(.league(.laLiga))
        store.setLeagues([.premierLeague])
        #expect(store.page == .timeline)
        #expect(self.store(defaults).leagues == [.premierLeague])
        store.setLeagues([])
        #expect(store.leagues.count == League.allCases.count)
    }

    @Test func hiddenLeaguesKeepYourTeamsAndRevealedMatches() async throws {
        let store = store(makeDefaults())
        await store.refreshAll()
        func shown() -> [Match] {
            let line = store.timeline(followingOnly: false)
            return (line.past + line.future).flatMap(\.matches) + line.finishedToday + line.live + line.laterToday
        }
        let hidden = try #require(shown().first { $0.league != .premierLeague })
        store.setLeagues([.premierLeague])
        #expect(shown().allSatisfy { $0.league == .premierLeague })
        store.reveal(matchID: hidden.id)
        #expect(shown().contains { $0.id == hidden.id })
        let other = self.store(makeDefaults())
        await other.refreshAll()
        other.setLeagues([.premierLeague])
        other.toggleFollow(hidden.home)
        let line = other.timeline(followingOnly: false)
        #expect(((line.past + line.future).flatMap(\.matches) + line.finishedToday + line.live + line.laterToday).contains { $0.id == hidden.id })
    }
}
