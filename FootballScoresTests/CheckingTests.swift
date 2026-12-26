import Foundation
import Testing
@testable import FootballScores

/// Serves whatever matches a test sets, and counts what is asked for.
private actor Counting: ScoreProvider {
    var matches: [Match]
    private(set) var dayRequests: [League] = []
    private(set) var tableRequests = 0
    init(_ matches: [Match]) { self.matches = matches }
    func set(_ new: [Match]) { matches = new; dayRequests = []; tableRequests = 0 }

    func matches(in league: League, on day: Date) async throws -> [Match] {
        dayRequests.append(league)
        try await Task.sleep(for: .milliseconds(5))
        return matches.filter { $0.league == league && Calendar.current.isDate($0.kickoff, inSameDayAs: day) }
    }
    func matches(in league: League, monthOf date: Date) async throws -> [Match] {
        matches.filter { $0.league == league && Calendar.current.isDate($0.kickoff, equalTo: date, toGranularity: .month) }
    }
    func table(of league: League) async throws -> [Standing] { tableRequests += 1; return [] }
    func leaders(of league: League) async throws -> Leaders { Leaders(scorers: [], assists: []) }
    func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
}

@MainActor
struct CheckingTests {
    private func match(_ kickoff: Date, _ phase: Match.Phase = .scheduled) -> Match {
        func team(_ id: String) -> Team { Team(id: id, name: id, shortName: id, abbreviation: id, logo: nil) }
        return Match(id: "m", league: .premierLeague, kickoff: kickoff, home: team("1"), away: team("2"), homeScore: 0,
                     awayScore: 0, shootout: nil, phase: phase, venue: nil, events: [])
    }
    private func store(_ provider: Counting) -> ScoreStore {
        ScoreStore(provider: provider, defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }
    private func seconds(_ store: ScoreStore, at date: Date) -> Double {
        let parts = store.pollInterval(at: date).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// The most important rule: however long the wait, it ends before a match starts.
    @Test func neverSleepsThroughAKickoff() async {
        let kickoff = Date.now.addingTimeInterval(20 * 24 * 3600)
        let store = store(Counting([match(kickoff)]))
        await store.refreshAll()
        var now = Date.now, checks = 0
        while now < kickoff.addingTimeInterval(-600) {
            now += seconds(store, at: now)
            checks += 1
        }
        #expect(now <= kickoff.addingTimeInterval(-500))
        #expect(checks < 150) // It was 5,760 at one every five minutes.
        #expect(store.pollInterval(at: now) == .seconds(60))
        #expect(store.pollInterval(at: kickoff.addingTimeInterval(3600)) == .seconds(60)) // A delayed start.
    }

    @Test func aMatchTheFeedForgotStopsCounting() async {
        let kickoff = Date.now.addingTimeInterval(3600)
        let store = store(Counting([match(kickoff)]))
        await store.refreshAll()
        // Once a minute while it could still start, then not. How long it waits after that depends on how near midnight is.
        #expect(store.pollInterval(at: kickoff) == .seconds(60))
        #expect(store.pollInterval(at: kickoff.addingTimeInterval(4 * 3600)) != .seconds(60))
    }

    @Test func liveMatchesSlowDownOnlyWhenNobodyIsWaiting() async {
        let store = store(Counting([match(.now, .live(clock: "5'"))]))
        await store.refreshAll()
        #expect(store.pollInterval() == .seconds(15))
        store.windowChanged(isVisible: false, isClosed: true)
        #expect(store.pollInterval() == .seconds(120))
        store.menuBarChoice = .all // Any goal is now announced in the menu bar.
        #expect(store.pollInterval() == .seconds(15))
        store.menuBarChoice = .yours
        #expect(store.pollInterval() == .seconds(120))
        store.toggleFollow(match(.now).home)
        #expect(store.pollInterval() == .seconds(15))
    }

    @Test func overlappingRefreshesShareOneRequest() async {
        let provider = Counting([match(.now)]), store = store(provider)
        async let first: Void = store.refreshAll()
        async let second: Void = store.refreshAll()
        _ = await (first, second)
        #expect(await provider.dayRequests.count == League.allCases.count)
    }

    @Test func tablesReloadOnlyAfterAResult() async {
        let provider = Counting([match(.now, .live(clock: "90'"))]), store = store(provider)
        await store.refreshAll()
        #expect(await provider.tableRequests == League.allCases.count)
        await store.refreshAll()
        #expect(await provider.tableRequests == League.allCases.count)
    }
}
