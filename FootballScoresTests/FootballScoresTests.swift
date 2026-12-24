import Foundation
import Testing
@testable import FootballScores

private func feed(state: String, name: String, detail: String, clock: String = "0'",
                  details: String = "[]", home: String = "2", away: String = "1") -> Data {
    Data("""
    {"events":[{"id":"1","date":"2026-12-26T12:30Z",
      "status":{"displayClock":"\(clock)","type":{"name":"\(name)","state":"\(state)","completed":false,
        "description":"\(detail)","shortDetail":"\(detail)"}},
      "competitions":[{"details":\(details),"competitors":[
        {"homeAway":"home","score":"\(home)","team":{"id":"10","displayName":"Home FC","abbreviation":"HOM"}},
        {"homeAway":"away","score":"\(away)","team":{"id":"20","displayName":"Away FC","abbreviation":"AWY"}}]}]}]}
    """.utf8)
}

struct FeedTests {
    @Test func liveMatch() throws {
        let data = feed(state: "in", name: "STATUS_SECOND_HALF", detail: "67'", clock: "67'")
        let match = try #require(try ESPNScoreProvider.decode(data, league: .premierLeague).first)
        #expect(match.phase == .live(clock: "67'"))
        #expect((match.homeScore, match.awayScore) == (2, 1))
        #expect(match.kickoff == Date(timeIntervalSince1970: 1_798_288_200))
    }

    @Test(arguments: [
        ("in", "STATUS_HALFTIME", "HT", Match.Phase.live(clock: "HT")),
        ("post", "STATUS_FULL_TIME", "FT", .finished(label: "FT")),
        ("post", "STATUS_POSTPONED", "Postponed", .disrupted(label: "Postponed")),
        ("pre", "STATUS_SCHEDULED", "Scheduled", .scheduled),
    ])
    func phases(state: String, name: String, detail: String, expected: Match.Phase) throws {
        let data = feed(state: state, name: name, detail: detail)
        #expect(try ESPNScoreProvider.decode(data, league: .laLiga).first?.phase == expected)
    }

    @Test(arguments: [("final", true), ("promotion-final", true), ("semifinals", false), ("2026-27-english-premier-league", false)])
    func onlyFinalsAreOnNeutralGround(stage: String, isNeutral: Bool) throws {
        let plain = String(decoding: feed(state: "pre", name: "STATUS_SCHEDULED", detail: "Scheduled"), as: UTF8.self)
        #expect(try ESPNScoreProvider.decode(Data(plain.utf8), league: .championsLeague).first?.isNeutral == false)
        let staged = plain.replacingOccurrences(of: "\"id\":\"1\",", with: "\"id\":\"1\",\"season\":{\"slug\":\"\(stage)\"},")
        #expect(try ESPNScoreProvider.decode(Data(staged.utf8), league: .championsLeague).first?.isNeutral == isNeutral)
    }

    @Test func eventsWithMissingPlayers() throws {
        let details = """
        [{"clock":{"displayValue":"9'"},"team":{"id":"10"},"scoringPlay":true,"ownGoal":true,
          "athletesInvolved":[{"displayName":"A Defender"}]},
         {"clock":{"displayValue":"30'"},"team":{"id":"20"},"redCard":true}]
        """
        let data = feed(state: "in", name: "STATUS_FIRST_HALF", detail: "31'", details: details)
        let events = try #require(try ESPNScoreProvider.decode(data, league: .championship).first).events
        #expect(events.map(\.kind) == [.ownGoal, .redCard])
        #expect(events.map(\.player) == ["A Defender", nil])
        #expect(events[0].teamID == "10")
    }

    @Test func localDayCoversBothFeedDays() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let day = try #require(london.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12)))
        #expect(ESPNScoreProvider.feedDays(covering: day, calendar: london) == ["20261225", "20261226"])
    }
}

private actor Flaky: ScoreProvider {
    var failing = false
    func setFailing(_ value: Bool) { failing = value }
    func matches(in league: League, on day: Date) async throws -> [Match] {
        if failing { throw URLError(.notConnectedToInternet) }
        return try await SampleScoreProvider().matches(in: league, on: day)
    }
    func matches(in league: League, monthOf date: Date) async throws -> [Match] {
        if failing { throw URLError(.notConnectedToInternet) }
        return try await SampleScoreProvider().matches(in: league, monthOf: date)
    }
    func table(of league: League) async throws -> [Standing] {
        if failing { throw URLError(.notConnectedToInternet) }
        return try await SampleScoreProvider().table(of: league)
    }
    func leaders(of league: League) async throws -> Leaders {
        if failing { throw URLError(.notConnectedToInternet) }
        return try await SampleScoreProvider().leaders(of: league)
    }
    func detail(of match: Match) async throws -> MatchDetail {
        if failing { throw URLError(.notConnectedToInternet) }
        return try await SampleScoreProvider().detail(of: match)
    }
}

@MainActor
struct StoreTests {
    private func makeDefaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

    @Test func timelineSplitsAroundNow() async {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let timeline = store.timeline
        #expect(timeline.past.flatMap(\.matches).map(\.id).sorted() == ["sample1", "sample2"])
        #expect(timeline.finishedToday.map(\.id) == ["sample3"])
        #expect(timeline.live.map(\.id).sorted() == ["sample4", "sample5"])
        #expect(timeline.laterToday.map(\.id) == ["sample6"])
        #expect(timeline.future.flatMap(\.matches).map(\.id) == ["sample7", "sample8"])
        #expect(!timeline.hasEarlier)
    }

    @Test func keepsScoresWhenRefreshFails() async {
        let provider = Flaky()
        let store = ScoreStore(provider: provider, defaults: makeDefaults())
        await store.refreshAll()
        await provider.setFailing(true)
        await store.refreshAll()
        #expect(store.liveMatches.count == 2)
        #expect(store.errorMessage != nil)
    }

    @Test func recoversAfterStartingOffline() async {
        let provider = Flaky()
        await provider.setFailing(true)
        let store = ScoreStore(provider: provider, defaults: makeDefaults())
        await store.refreshAll()
        #expect(!store.hasMatches && store.errorMessage != nil && store.pollInterval() == .seconds(60))
        await provider.setFailing(false)
        await store.refreshAll()
        #expect(store.errorMessage == nil)
        #expect(!store.timeline.past.isEmpty && !store.timeline.future.isEmpty)
    }

    @Test func followingDrivesMenuBarFilterAndPersists() async throws {
        let defaults = makeDefaults()
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: defaults)
        await store.refreshAll()
        #expect(store.menuBarMatch == nil)
        let match = try #require(store.liveMatches.first { $0.id == "sample4" })
        #expect(!store.isOpen(match))
        store.toggleFollow(match.home)
        #expect(store.menuBarMatch?.id == match.id)
        #expect(store.isOpen(match))
        store.toggleOpen(match)
        #expect(!store.isOpen(match))
        store.showsFollowingOnly = true
        #expect(store.timeline.live.map(\.id) == ["sample4"])
        #expect(store.timeline.future.flatMap(\.matches).map(\.id) == ["sample8"])
        #expect(ScoreStore(provider: SampleScoreProvider(), defaults: defaults).isFollowing(match.home))
        #expect(store.pollInterval() == .seconds(30))
    }

    @Test func previewsOnlyFollowedTeamsNextMatch() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let previews = { store.matches(in: .premierLeague).filter(store.hasPreview).map(\.id) }
        #expect(previews().isEmpty)
        // Fulham are playing now, so their next match is the one after.
        store.toggleFollow(try #require(store.liveMatches.first { $0.id == "sample4" }).home)
        #expect(previews() == ["sample8"])
    }

    @Test func workedOutPlaceAfterWin() async {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        #expect(store.rankAfterWin(of: "370", in: .premierLeague) == 5) // 6th: 20 + 3 passes Hull on 22.
        #expect(store.rankAfterWin(of: "366", in: .premierLeague) == nil) // 8th: 13 + 3 passes nobody.
        #expect(store.rankAfterWin(of: "364", in: .premierLeague) == nil) // Already top.
    }

    @Test func tablesSurviveFailedRefresh() async {
        let provider = Flaky()
        let store = ScoreStore(provider: provider, defaults: makeDefaults())
        await store.refreshAll()
        await provider.setFailing(true)
        await store.refreshAll()
        #expect(store.standing(of: "370", in: .premierLeague)?.rank == 6)
        #expect(store.mainLeague(of: "370") == .premierLeague)
    }

    @Test func resultsReadFromTheTeamsSide() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let match = try #require(store.results(of: "306").first { $0.id == "sample1" }) // Everton 1–0 Hull
        #expect(match.result(for: "306") == .loss && match.result(for: "368") == .win)
        #expect(match.score(for: "306") == (0, 1))
        #expect(match.opponent(of: "306").id == "368")
    }

    @Test func alertsAndJumpingLeaveTheTeamPage() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let team = try #require(store.liveMatches.first).home
        store.open(team)
        store.reveal(matchID: "sample5")
        #expect(store.openTeam == nil)
        store.open(team)
        store.jumpToNow()
        #expect(store.openTeam == nil)
    }

    @Test func backRetracesTeamPages() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let match = try #require(store.liveMatches.first)
        store.open(match.home)
        store.open(match.home) // Opening the page that's already showing adds nothing.
        store.open(match.away)
        #expect(store.openTeam == match.away && store.previousTeam == match.home)
        store.closeTeam()
        #expect(store.openTeam == match.home && store.previousTeam == nil)
        store.closeTeam()
        store.closeTeam()
        #expect(store.openTeam == nil)
        // Jumping to a match leaves every page, not just the last.
        store.open(match.home)
        store.open(match.away)
        store.reveal(matchID: "sample5")
        #expect(store.openTeam == nil)
    }

    @Test func decodesTable() throws {
        let json = """
        {"children":[{"standings":{"entries":[
        {"team":{"id":"2","displayName":"Second FC","shortDisplayName":"Second"},"stats":[{"name":"rank","value":2},{"name":"points","value":10},{"name":"pointDifferential","value":-3},{"name":"gamesPlayed","value":5}]},
        {"team":{"id":"1","displayName":"First FC","logos":[{"href":"https://example.com/1.png"}]},"stats":[{"name":"rank","value":1},{"name":"points","value":12},{"type":"x"}]}
        ]}}]}
        """
        let table = try ESPNScoreProvider.decodeTable(Data(json.utf8))
        #expect(table.map(\.id) == ["1", "2"])
        #expect(table[0].team.shortName == "First FC" && table[0].team.logo != nil)
        #expect(table[1].goalDifference == -3 && table[1].played == 5 && table[1].points == 10)
    }

    @Test func alertsReturnToTheTimelineFromALeague() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        #expect(store.page == .timeline) // Where the app opens.
        await store.refreshAll()
        let team = try #require(store.liveMatches.first).home
        store.show(.league(.laLiga))
        store.showOnly(team)
        store.closeTeam()
        #expect(store.page == .league(.laLiga)) // Back returns to the league.
        store.open(team)
        store.reveal(matchID: "sample5")
        #expect(store.page == .timeline && store.openTeam == nil)
        store.show(.league(.laLiga))
        store.jumpToNow()
        #expect(store.page == .timeline)
    }

    @Test func leaguePagesListOnlyTheirMatches() async {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        #expect(store.matches(in: .championship).map(\.id) == ["sample2", "sample5"])
        #expect(store.matches(in: .laLiga).isEmpty)
    }

    @Test func leadersAndStatsSurviveFailedRefresh() async throws {
        let provider = Flaky()
        let store = ScoreStore(provider: provider, defaults: makeDefaults())
        await store.refreshAll()
        let match = try #require(store.liveMatches.first)
        for failing in [false, true] {
            await provider.setFailing(failing)
            await store.loadLeaders(of: .premierLeague)
            await store.loadDetail(of: match)
            #expect(store.leaders[.premierLeague]?.scorers.first?.value == 9)
            #expect(store.details[match.id]?.stats.count == 3)
        }
    }

    @Test func leadingPlayersLoadOnlyWhenShown() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        #expect(store.tables.count == League.allCases.count)
        #expect(store.leaders.isEmpty && store.details.isEmpty)
        await store.loadLeaders(of: .premierLeague)
        #expect(store.leaders[.premierLeague]?.scorers.first?.value == 9)
    }

    @Test func statsLoadedDuringAMatchAreNotFinal() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        let live = try #require(store.liveMatches.first { $0.id == "sample4" })
        await store.loadDetail(of: live)
        #expect(!store.hasFinalDetail(of: live))
        let over = Match(id: live.id, league: live.league, kickoff: live.kickoff, home: live.home, away: live.away,
                         homeScore: 2, awayScore: 1, shootout: nil, phase: .finished(label: "FT"), venue: nil, events: [])
        #expect(!store.hasFinalDetail(of: over)) // Needs loading once more.
        await store.loadDetail(of: over)
        #expect(store.hasFinalDetail(of: over))
    }

    @Test func listsFollowedTeamsByName() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        // Fulham are in the table. Bolton are only in a match.
        store.toggleFollow(try #require(store.liveMatches.first { $0.id == "sample4" }).home)
        store.toggleFollow(try #require(store.liveMatches.first { $0.id == "sample5" }).home)
        #expect(store.followedTeamList.map(\.shortName) == ["Bolton", "Fulham"])
    }

    @Test func decodesLeaders() throws {
        let json = """
        {"stats":[{"name":"goalsLeaders","leaders":[
          {"value":15.0,"athlete":{"id":"1","displayName":"A Striker","team":{"id":"10","displayName":"Home FC"}}},
          {"value":9.0,"athlete":{"id":"2","displayName":"No Club"}},{"value":8.0}]}]}
        """
        let leaders = try ESPNScoreProvider.decodeLeaders(Data(json.utf8))
        #expect(leaders.scorers.map(\.value) == [15, 9] && leaders.scorers[0].teamID == "10")
        #expect(leaders.assists.isEmpty)
    }

    @Test func decodesMatchStatsWithSidesTheRightWayRound() throws {
        // The feed lists the away side first here, and gives only one side's shots.
        let json = """
        {"boxscore":{"teams":[
          {"team":{"id":"20"},"statistics":[{"name":"possessionPct","displayValue":"31.9"},{"name":"redCards","displayValue":"0"}]},
          {"team":{"id":"10"},"statistics":[{"name":"possessionPct","displayValue":"68.1"},{"name":"redCards","displayValue":"0"},{"name":"totalShots","displayValue":"19"}]}]},
         "gameInfo":{"attendance":39699,"venue":{"address":{"city":"London"}}}}
        """
        let detail = try ESPNScoreProvider.decodeDetail(Data(json.utf8), homeID: "10", awayID: "20")
        #expect(detail.stats.map(\.label) == ["Possession", "Red cards"])
        #expect(detail.stats[0].text(detail.stats[0].home) == "68%" && detail.stats[1].homeShare == nil)
        #expect(detail.city == "London" && detail.attendance == 39699)
        #expect(try ESPNScoreProvider.decodeDetail(Data("{}".utf8), homeID: "10", awayID: "20").stats.isEmpty)
    }

    @Test func seasonStartsInTheSummer() throws {
        let calendar = Calendar(identifier: .gregorian)
        func season(_ year: Int, _ month: Int) throws -> String {
            League.season(on: try #require(calendar.date(from: DateComponents(year: year, month: month, day: 15))), calendar: calendar)
        }
        #expect(try season(2026, 12) == "2026/27" && season(2027, 5) == "2026/27" && season(2027, 8) == "2027/28")
    }

    @Test func revealOpensMatchAndShowsEverything() async {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: makeDefaults())
        await store.refreshAll()
        store.showsFollowingOnly = true
        store.reveal(matchID: "sample5")
        #expect(!store.showsFollowingOnly)
        #expect(store.scrollRequest?.matchID == "sample5")
        #expect(store.expansion?.match.id == "sample5" && store.expansion?.origin == nil)
    }
}

struct AlertTests {
    private let all = Set(AlertKind.allCases)

    private func match(_ home: Int, _ away: Int, _ phase: Match.Phase = .live(clock: "50'"),
                       kickoff: Date = .now, events: [MatchEvent] = []) -> Match {
        func team(_ id: String) -> Team { Team(id: id, name: id, shortName: id, abbreviation: id, logo: nil) }
        return Match(id: "m", league: .premierLeague, kickoff: kickoff, home: team("Home"), away: team("Away"),
                     homeScore: home, awayScore: away, shootout: nil, phase: phase, venue: nil, events: events)
    }

    private func titles(_ updates: [Match], enabled: Set<AlertKind>? = nil) -> [String] {
        var tracker = AlertTracker()
        return updates.flatMap { tracker.update(with: [$0], enabled: enabled ?? all) }.map(\.title)
    }

    @Test func wholeMatch() {
        #expect(titles([match(0, 0, .scheduled), match(0, 0), match(0, 0), match(1, 0), match(1, 0),
                        match(1, 1), match(1, 1, .finished(label: "FT")), match(1, 1, .finished(label: "FT"))])
            == ["Kick-off: Home v Away", "Home goal! Home 1–0 Away", "Away goal! Home 1–1 Away",
                "Full time: Home 1–1 Away"])
    }

    @Test func openingTheAppMidMatchIsSilent() {
        #expect(titles([match(3, 2)]).isEmpty)
    }

    @Test func namesTheScorer() {
        var tracker = AlertTracker()
        _ = tracker.update(with: [match(0, 0)], enabled: all)
        let goal = MatchEvent(id: 0, kind: .penalty, minute: "50'", player: "A Player", teamID: "Home")
        #expect(tracker.update(with: [match(1, 0, events: [goal])], enabled: all).map(\.body) == ["A Player (pen) 50'"])
    }

    @Test func staleScoreIsIgnoredButDisallowedGoalIsReported() {
        #expect(titles([match(1, 0), match(0, 0), match(1, 0)]).isEmpty)
        #expect(titles([match(1, 0), match(0, 0), match(0, 0)]) == ["Goal disallowed: Home 0–0 Away"])
    }

    @Test func oldNewsIsSilent() {
        let kickoff = Date.now.addingTimeInterval(-86_400)
        #expect(titles([match(0, 0, .scheduled, kickoff: kickoff),
                        match(2, 0, .finished(label: "FT"), kickoff: kickoff)]).isEmpty)
    }

    @Test func respectsSettings() {
        let updates = [match(0, 0, .scheduled), match(0, 0), match(1, 0), match(2, 0, .finished(label: "FT"))]
        #expect(titles(updates, enabled: [.goal]) == ["Home goal! Home 1–0 Away", "Home goal! Home 2–0 Away"])
        #expect(titles(updates, enabled: []).isEmpty)
    }
}

private extension ScoreStore {
    /// The timeline on screen.
    var timeline: Timeline { timeline(followingOnly: showsFollowingOnly) }
}
