import Foundation
import Observation
import Synchronization
import Testing
@testable import FootballScores

/// Following and unfollowing, and how little of the window each one redraws.
@MainActor struct FollowingTests {
    private func makeStore() async -> ScoreStore {
        let name = "following-\(UUID().uuidString)"
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: name)!)
        await store.refreshAll()
        return store
    }

    /// Whether a view that reads `value` would draw again after `change`.
    private func redraws(_ value: () -> Void, after change: () -> Void) -> Bool {
        let changed = Mutex(false)
        withObservationTracking(value) { changed.withLock { $0 = true } }
        change()
        return changed.withLock { $0 }
    }

    @Test func unfollowingRemovesATeamAtOnceAndNeverRepeatsIt() async throws {
        let store = await makeStore()
        let teams = Array(try #require(store.tables[.premierLeague]).prefix(3).map(\.team))
        teams.forEach(store.toggleFollow)
        #expect(store.followedTeamList.count == 3)
        for _ in 0..<3 { store.toggleFollow(teams[0]); store.toggleFollow(teams[0]) }
        #expect(Set(store.followedTeamList.map(\.id)).count == store.followedTeamList.count)
        store.toggleFollow(teams[0])
        #expect(Set(store.followedTeamList.map(\.id)) == Set(teams.dropFirst().map(\.id)))
        #expect(!store.isFollowing(teams[0]))
    }

    @Test func followingRedrawsOnlyThatTeamsMatches() async throws {
        let store = await makeStore()
        let match = try #require(store.matches(in: .premierLeague).first)
        let other = try #require(store.tables[.premierLeague]?.map(\.team).first { $0.id != match.home.id && $0.id != match.away.id })
        #expect(!redraws({ _ = store.isYours(match); _ = store.hasPreview(match) }, after: { store.toggleFollow(other) }))
        #expect(!redraws({ _ = store.timeline(followingOnly: false) }, after: { store.toggleFollow(other) }))
        #expect(redraws({ _ = store.isYours(match) }, after: { store.toggleFollow(match.home) }))
        #expect(store.isYours(match))
    }

    @Test func seasonsAndWeeksAreRememberedButStillFollowNewScores() async throws {
        let store = await makeStore()
        let team = try #require(store.tables[.premierLeague]?.first)
        #expect(store.season(of: team.id, in: .premierLeague)?.standing == team)
        // Reading a remembered one still has to notice new scores.
        #expect(redraws({ _ = store.season(of: team.id, in: .premierLeague) }, after: { store.addForTesting(id: "new-1") }))
        #expect(redraws({ _ = store.week(in: .premierLeague) }, after: { store.addForTesting(id: "new-2") }))
    }
}
