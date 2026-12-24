import Foundation
import Testing
@testable import FootballScores

@MainActor
struct ResetAndNewsTests {
    private func store(_ defaults: UserDefaults) -> ScoreStore { ScoreStore(provider: SampleScoreProvider(), defaults: defaults) }
    private func makeDefaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }
    private let team = Team(id: "370", name: "Fulham", shortName: "Fulham", abbreviation: "FUL", logo: nil)

    @Test func resetForgetsEverythingAndWelcomesAgain() async throws {
        let defaults = makeDefaults()
        let store = store(defaults)
        await store.refreshAll()
        let match = try #require(store.todaysMatches.first)
        store.toggleFollow(team)
        store.setLeagues([.laLiga])
        store.setAlert(.goal, enabled: false)
        store.setMuted(match.id, true)
        store.hidesScores = true
        store.showsFollowingOnly = true
        store.finishWelcome()
        store.show(.league(.laLiga))
        let mark = store.isFollowing(team)
        #expect(mark)
        store.reset()
        // Both now and the next time the app opens.
        for store in [store, self.store(defaults)] {
            #expect(store.followedTeams.isEmpty && !store.isFollowing(team))
            #expect(store.leagues.count == League.allCases.count && !store.hasChosenLeagues)
            #expect(store.enabledAlerts == Set(AlertKind.allCases))
            #expect(!store.isMuted(match) && !store.hidesScores && !store.showsFollowingOnly)
            #expect(store.page == .timeline && store.isWelcoming && !store.isShowingNews)
        }
    }

    @Test func newsShowsOnceAfterAnUpdate() {
        let defaults = makeDefaults()
        defaults.set(["370"], forKey: "followedTeams")
        let first = store(defaults)
        #expect(first.isShowingNews && !first.news.isEmpty)
        first.finishNews()
        #expect(!first.isShowingNews && !store(defaults).isShowingNews)
        first.showNews()
        #expect(first.isShowingNews && !first.news.isEmpty)
    }

    @Test func newPeopleSeeTheWelcomeInstead() {
        let defaults = makeDefaults()
        let first = store(defaults)
        #expect(first.isWelcoming && !first.isShowingNews)
        first.finishWelcome()
        #expect(!store(defaults).isShowingNews)
    }

    @Test func versionsCompareAsNumbers() {
        let releases = ["1.10", "1.9", "1.2", "1.1"].map { Release(version: $0, changes: []) }
        func unread(_ seen: String?, _ current: String) -> [String] { Release.unread(since: seen, current: current, in: releases).map(\.version) }
        #expect(unread("1.2", "1.10") == ["1.10", "1.9"])
        #expect(unread("1.2", "1.9") == ["1.9"])
        #expect(unread(nil, "1.1") == ["1.1"])
        #expect(unread("1.10", "1.10").isEmpty)
    }
}
