import Foundation
import Testing
@testable import FootballScores

@MainActor
struct MenuBarTests {
    /// Three live matches, where the test sets the last one's score.
    private actor ThreeMatches: ScoreProvider {
        private var goals = 0
        private var isOver = false
        private var isHalfTime = false, isNamed = false
        func reachHalfTime(_ isOn: Bool) { isHalfTime = isOn }
        func nameScorers() { isNamed = true }
        func score() { goals += 1 }
        func finish() { isOver = true }
        func matches(in league: League, on day: Date) async throws -> [Match] {
            func team(_ id: String) -> Team { Team(id: id, name: id, shortName: id, abbreviation: id, logo: nil) }
            guard league == .premierLeague else { return [] }
            return ["A", "B", "C"].map {
                Match(id: $0, league: league, kickoff: .now.addingTimeInterval(-60), home: team($0), away: team($0 + "2"), homeScore: 0,
                      awayScore: $0 == "C" ? goals : 0, shootout: nil, phase: isOver && $0 != "A" ? .finished(label: "FT") : .live(clock: isHalfTime && $0 == "B" ? "HT" : "9'"),
                      venue: nil, events: isNamed && $0 == "C" ? (0..<goals).map { MatchEvent(id: $0, kind: .penalty, minute: "\($0 + 8)'", player: "Raúl Jiménez", teamID: "C2") } : [])
            }
        }
        func matches(in league: League, monthOf date: Date) async throws -> [Match] { [] }
        func table(of league: League) async throws -> [Standing] { [] }
        func leaders(of league: League) async throws -> Leaders { Leaders(scorers: [], assists: []) }
        func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
    }

    private func makeStore(_ provider: ThreeMatches, defaults: UserDefaults, following: [String]) async throws -> ScoreStore {
        let store = ScoreStore(provider: provider, defaults: defaults)
        await store.refreshAll()
        for id in following { store.toggleFollow(try #require(store.match(id)).home) }
        return store
    }

    @Test func onlyYourTeamsMatchesTakeTurns() async throws {
        let store = try await makeStore(ThreeMatches(), defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["A", "C"])
        #expect(store.menuBarMatch?.id == "A")
        store.showNextInMenuBar()
        #expect(store.menuBarMatch?.id == "C")
        store.showNextInMenuBar()
        #expect(store.menuBarMatch?.id == "A")
    }

    @Test func goalsAndFullTimeJumpTheQueue() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["A", "B", "C"])
        #expect(store.menuBarMatch?.id == "A")
        store.menuBarNewsSeconds = 0.5
        await provider.nameScorers()
        await provider.score() // For the side that isn't followed, which matters just as much here.
        await store.refreshAll()
        let goal = try #require(store.menuBarMatch)
        #expect(goal.id == "C" && (store.menuBarGoal != nil))
        #expect(MenuBarScore.text(goal, goal: .init(nil)) == "GOAL! C 0–1 C2")
        #expect(MenuBarScore.text(goal, isHidden: true, goal: .init(nil)) == "C v C2 9'")
        try await Task.sleep(for: .seconds(1))
        #expect(store.menuBarGoal == nil)
        store.showNextInMenuBar()
        #expect(store.menuBarMatch?.id == "A")
        await provider.finish()
        await store.refreshAll()
        // Live matches come first, and results stay.
        #expect(store.menuBarMatches.map(\.id) == ["A", "B", "C"])
        #expect(store.menuBarMatch?.isFinished == true && store.menuBarGoal == nil)
        let first = store.menuBarMatch?.id
        try await Task.sleep(for: .seconds(0.75)) // B and C finished together, so the other one follows.
        #expect(store.menuBarMatch?.isFinished == true && store.menuBarMatch?.id != first)
    }

    @Test func goalFlashesThenStaysLit() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["C"])
        store.flashesGoals = { true }
        await provider.score()
        await store.refreshAll()
        var changes = 0, wasLit = store.isGoalLit
        for _ in 0..<140 {
            try await Task.sleep(for: .milliseconds(50))
            if store.isGoalLit != wasLit { changes += 1; wasLit.toggle() }
        }
        #expect(changes == 12 && store.isGoalLit && (store.menuBarGoal != nil))
        let match = try #require(store.menuBarMatch)
        let lit = MenuBarScore.text(match, goal: .init(nil)), dark = MenuBarScore.text(match, goal: .init(nil), isLit: false)
        #expect(!dark.contains("GOAL") && dark.contains("C 0–1 C2"))
        #expect(abs(MenuBarScore.width(lit) - MenuBarScore.width(dark)) < 1.5)
    }

    @Test func goalStaysLitWithReduceMotion() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["C"])
        store.flashesGoals = { false }
        await provider.score()
        await store.refreshAll()
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(50))
            #expect(store.isGoalLit && (store.menuBarGoal != nil))
        }
    }

    @Test func scorerIsNamedEvenIfTheNameComesLate() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["C"])
        await provider.score()
        await store.refreshAll()
        let match = try #require(store.menuBarMatch)
        #expect(MenuBarScore.text(match, goal: store.menuBarGoal) == "GOAL! C 0–1 C2")
        await provider.nameScorers()
        await store.refreshAll()
        let named = try #require(store.menuBarMatch)
        #expect(MenuBarScore.text(named, goal: store.menuBarGoal) == "PENALTY! C 0–1 C2 Jiménez 8'")
    }

    @Test func namesStayShort() {
        func goal(_ player: String?, _ kind: MatchEvent.Kind = .goal) -> String? {
            MenuBarScore.Goal(MatchEvent(id: 0, kind: kind, minute: "45'+1'", player: player, teamID: "1")).scorer
        }
        #expect(goal("Casemiro") == "Casemiro 45'+1'")
        #expect(goal("Virgil van Dijk") == "van Dijk 45'+1'")
        #expect(goal("Ilia Gruev", .ownGoal) == "Gruev (og) 45'+1'")
        #expect(goal("Trent Alexander-Arnold") == "Alexander-Arn… 45'+1'")
        #expect(goal(nil) == nil)
    }

    @Test func halfTimeShowsAtOnceButOnlyOnce() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["A", "B", "C"])
        store.menuBarNewsSeconds = 0.3
        #expect(store.menuBarMatch?.id == "A")
        await provider.reachHalfTime(true)
        await store.refreshAll()
        #expect(store.menuBarMatch?.id == "B" && store.menuBarGoal == nil)
        try await Task.sleep(for: .seconds(0.6))
        store.showNextInMenuBar()
        #expect(store.menuBarMatch?.id == "C")
        // The feed can go back to the first half for a moment.
        for isOn in [false, true] {
            await provider.reachHalfTime(isOn)
            await store.refreshAll()
        }
        #expect(store.menuBarMatch?.id == "C")
    }

    @Test func oneMatchPrefersALiveOneThenTheLatestResult() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["A", "B"])
        store.menuBarChoice = .one
        await provider.finish()
        await store.refreshAll()
        #expect(store.menuBarMatch?.id == "A")
        store.toggleFollow(try #require(store.match("A")).home)
        #expect(store.menuBarMatch?.id == "B")
    }

    @Test func hiddenScoresStayHiddenAtFullTime() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["C"])
        await provider.score()
        await provider.finish()
        await store.refreshAll()
        let match = try #require(store.menuBarMatch)
        #expect(MenuBarScore.text(match, isHidden: store.hides(match)) == "C 0–1 C2 FT")
        store.hidesScores = true
        #expect(MenuBarScore.text(match, isHidden: store.hides(match)) == "C v C2 FT")
        #expect(!MenuBarScore.padded(match, among: [match], hides: store.hides).contains("1"))
        #expect(!store.spoken(match).contains("1"))
    }

    @Test func showingOneMatchStaysPutAndIsRemembered() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!, provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: defaults, following: ["A", "C"])
        store.menuBarChoice = .one
        store.showNextInMenuBar()
        await provider.score()
        await store.refreshAll()
        #expect(store.menuBarMatch?.id == "A")
        #expect(ScoreStore(provider: provider, defaults: defaults).menuBarChoice == .one)
    }

    @Test func everyMatchCanTakeTurnsWithoutFollowingAnyone() async throws {
        let provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: UserDefaults(suiteName: UUID().uuidString)!, following: [])
        #expect(store.menuBarMatch == nil)
        store.menuBarChoice = .all
        #expect(store.menuBarMatches.map(\.id) == ["A", "B", "C"])
        await provider.score()
        await store.refreshAll()
        #expect(store.menuBarMatch?.id == "C")
        store.setLeagues([.laLiga]) // Leagues hidden from the timeline stay out of the menu bar too.
        #expect(store.menuBarMatch == nil)
    }

    @Test func keepsTheChoiceMadeInTheLastVersion() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarChoice == .yours)
        defaults.set(false, forKey: "cyclesMenuBar")
        #expect(ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarChoice == .one)
    }

    @Test func oneSwitchStopsEveryAlertAndRemembersTheKinds() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!, provider = ThreeMatches()
        let store = try await makeStore(provider, defaults: defaults, following: ["C"])
        var sent = 0
        store.onAlert = { _ in sent += 1 }
        store.setAlert(.kickoff, enabled: false)
        store.setAllowsAlerts(false)
        await provider.score()
        await store.refreshAll()
        #expect(sent == 0)
        #expect(!ScoreStore(provider: provider, defaults: defaults).allowsAlerts)
        store.setAllowsAlerts(true)
        #expect(store.enabledAlerts == [.goal, .fullTime])
        await provider.score()
        await store.refreshAll()
        #expect(sent == 1)
        AlertKind.allCases.forEach { store.setAlert($0, enabled: false) }
        store.setAllowsAlerts(true)
        #expect(store.enabledAlerts == Set(AlertKind.allCases))
    }

    @Test func takesTurnsByItself() async throws {
        let store = try await makeStore(ThreeMatches(), defaults: UserDefaults(suiteName: UUID().uuidString)!, following: ["A", "C"])
        store.menuBarSeconds = 120
        store.menuBarSeconds = 5 // A shorter time counts at once, not after the two minutes.
        try await Task.sleep(for: .seconds(7))
        #expect(store.menuBarMatch?.id == "C")
    }

    @Test func remembersTheTimeAndIgnoresNonsense() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarSeconds == 10)
        ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarSeconds = 60
        #expect(ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarSeconds == 60)
        defaults.set(-3, forKey: "menuBarSeconds")
        #expect(ScoreStore(provider: ThreeMatches(), defaults: defaults).menuBarSeconds == 10)
    }

    @Test func turnsAreEquallyWide() async throws {
        func match(_ home: String, _ away: String, _ clock: String) -> Match {
            func team(_ name: String) -> Team { Team(id: name, name: name, shortName: name, abbreviation: name, logo: nil) }
            return Match(id: home, league: .premierLeague, kickoff: .now, home: team(home), away: team(away), homeScore: 1, awayScore: 0,
                         shootout: nil, phase: .live(clock: clock), venue: nil, events: [])
        }
        let all = [match("WHU", "MNC", "45'+2'"), match("LIV", "FUL", "HT")]
        let widths = all.map { MenuBarScore.width(MenuBarScore.padded($0, among: all)) }
        #expect(abs(widths[0] - widths[1]) < 1.5)
        #expect(MenuBarScore.padded(all[0], among: [all[0]]) == "WHU 1–0 MNC 45'+2'")
    }
}
