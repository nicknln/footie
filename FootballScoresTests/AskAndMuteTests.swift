import CoreGraphics
import Foundation
import ImageIO
import Testing
import UserNotifications
@testable import FootballScores

@MainActor
struct AskAndMuteTests {
    private func sampleStore(_ defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!) async -> ScoreStore {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: defaults)
        await store.refreshAll()
        return store
    }

    private func question(_ topic: Question.Topic, _ teams: String..., when: Question.When = .anyTime) -> Question { Question(teams: teams, topic: topic, when: when) }

    @Test func followUpsKeepTheMatchBeingTalkedAbout() async throws {
        let store = await sampleStore()
        let done = try #require(store.todaysMatches.first { $0.isFinished && $0.homeScore + $0.awayScore > 0 && !$0.events.isEmpty })
        let first = "How did \(done.home.shortName) get on?"
        let result = store.answer(first, try #require(store.understand(first, question(.results, done.home.shortName))))
        #expect(result.matches == [done])
        // The model repeating or inventing a team makes no difference.
        let scorers = store.answer("and who scored?", try #require(store.understand("and who scored?", question(.scorers, "Barcelona"), after: result.context)))
        #expect(scorers.matches == [done])
        for goal in done.events.filter(\.isGoal) {
            let line = try #require(done.scorers.first { $0.name == goal.player && $0.team.id == goal.teamID })
            #expect(line.minutes.contains { $0.hasPrefix(goal.minute) })
        }
        let next = store.answer("who do they play next?", try #require(store.understand("who do they play next?", question(.fixtures), after: scorers.context)))
        #expect(next.context?.teams == [done.home])
    }

    /// Alpha: won at home, lost away, drew at home, then lost at home.
    private actor FourResults: ScoreProvider {
        func matches(in league: League, on day: Date) async throws -> [Match] { [] }
        func matches(in league: League, monthOf date: Date) async throws -> [Match] {
            guard league == .premierLeague, Calendar.current.isDate(date, equalTo: .now, toGranularity: .month) else { return [] }
            func team(_ name: String) -> Team { Team(id: name, name: name, shortName: name, abbreviation: name, logo: nil) }
            func match(_ id: Int, _ home: String, _ score: (Int, Int), _ away: String) -> Match {
                Match(id: "\(id)", league: league, kickoff: .now.addingTimeInterval(Double(id - 5) * 86400), home: team(home), away: team(away), homeScore: score.0, awayScore: score.1,
                      shootout: nil, phase: .finished(label: "FT"), venue: nil, events: [])
            }
            return [match(1, "Alpha", (2, 0), "Bravo"), match(2, "Bravo", (3, 1), "Alpha"), match(3, "Alpha", (1, 1), "Bravo"), match(4, "Alpha", (0, 1), "Bravo")]
        }
        func table(of league: League) async throws -> [Standing] {
            guard league == .premierLeague else { return [] }
            return ["Bravo", "Alpha"].enumerated().map { Standing(team: Team(id: $1, name: $1, shortName: $1, abbreviation: $1, logo: nil), rank: $0 + 1, played: 4, goalDifference: 0, points: 7 - $0 * 3) }
        }
        func leaders(of league: League) async throws -> Leaders { Leaders(scorers: [], assists: []) }
        func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
    }

    @Test func lastWinIsAWin() async throws {
        let store = ScoreStore(provider: FourResults(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        func ask(_ text: String, _ topic: Question.Topic = .results, after earlier: Answer.Context? = nil) throws -> Answer {
            // The model is what reads "alphas" as Alpha.
            store.answer(text, try #require(store.understand(text, text.contains("alphas") ? question(topic, "Alpha") : question(topic), after: earlier)))
        }
        let win = try ask("alphas last win", .somethingElse)
        #expect(win.matches.map(\.id) == ["1"] && win.words.contains("2–0") && win.words.contains("3 league matches since"))
        let away = try ask("When did Alpha last lose away?")
        #expect(away.matches.map(\.id) == ["2"] && away.words.contains("3–1"))
        #expect(try ask("Alpha's last draw", .fixtures).matches.map(\.id) == ["3"])
        #expect(try ask("Alpha's last home game").matches.map(\.id) == ["4"])
        // It carries on to another team, and to their next question.
        #expect(try ask("what about Bravo", after: win.context).matches.map(\.id) == ["4"])
        #expect(try ask("last defeat", after: win.context).matches.map(\.id) == ["4"])
        // Something that never happened says so, instead of offering another match.
        let none = try ask("Alpha's last away win")
        #expect(none.matches.isEmpty && none.words.contains("no league away wins"))
        // Whether they won isn't asking for the last time they did.
        #expect(try ask("Did Alpha win?").matches.map(\.id) == ["4"])
        // Its card opens even when the timeline doesn't have the match.
        let older = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        older.expand(win.matches[0], from: nil)
        #expect(older.match("1") == nil && older.expansion?.match.homeScore == 2)
        store.hidesScores = true
        #expect(try ask("alphas last win").words.contains("hidden"))
    }

    @Test func askOpensOverAnyPageAndKeepsItsConversation() async throws {
        let store = await sampleStore()
        let team = try #require(store.tables.values.first { !$0.isEmpty }?.first?.team)
        store.show(.league(.laLiga))
        store.open(team)
        store.ask("Who scored?")
        store.ask("Who scored?") // Return pressed twice.
        #expect(store.conversation.count == 1 && store.isAsking)
        #expect(store.page == .league(.laLiga) && store.openTeam == team)
        store.startAsking()
        #expect(!store.isAsking && store.conversation.count == 1)
        store.closeAnswer()
        #expect(store.asked == nil)
    }

    @Test func goingToAnotherPageClosesAsk() async throws {
        let store = await sampleStore()
        let team = try #require(store.tables.values.first { !$0.isEmpty }?.first?.team)
        store.ask("live matches")
        for go in [{ store.show(.league(.laLiga)) }, { store.showOnly(team) }, { store.closeTeam() }, { store.jumpToNow() }] {
            store.isAsking = true
            go()
            #expect(!store.isAsking && store.conversation.count == 1)
        }
        // A match opened from an answer keeps the answer beside it.
        store.show(.league(.laLiga))
        store.isAsking = true
        store.expand(try #require(store.liveMatches.first), from: nil)
        store.showTimelineKeepingCard()
        #expect(store.isAsking && store.page == .timeline && store.expansion != nil)
    }

    @Test func misheardClubsArePutRight() async throws {
        func club(_ name: String) -> Team { Team(id: name, name: name, shortName: name, abbreviation: "", logo: nil) }
        let teams = ["Leeds", "Atlético Madrid", "Ipswich", "Coventry", "Brighton", "Fulham", "Chelsea"].map(club)
        func fixed(_ heard: String) -> String { SpokenNames.corrected(heard, teams: teams) }
        #expect(fixed("Where are leads in the table?") == "Where are Leeds in the table?")
        #expect(fixed("Who leads the table?") == "Who leads the table?")
        #expect(fixed("When do I switch play next?") == "When do Ipswich play next?")
        #expect(fixed("Who scored for Atlantico Madrid?") == "Who scored for Atlético Madrid?")
        // Ordinary words and names it already heard stay as they are.
        for heard in ["How did Fulham get on?", "Which country are they from?", "Premier League fixtures this weekend"] { #expect(fixed(heard) == heard) }
    }

    @Test func whatAboutAsksTheSameOfAnotherTeam() async throws {
        let store = await sampleStore()
        let teams = store.tables.values.first { $0.count > 1 }.map { [$0[0].team, $0[1].team] } ?? []
        try #require(teams.count == 2)
        let first = try #require(store.understand("Where are \(teams[0].shortName) in the table?", question(.tablePosition, teams[0].shortName)))
        let second = try #require(store.understand("What about \(teams[1].shortName)?", question(.fixtures, teams[1].shortName), after: first))
        #expect(second.topic == .tablePosition && second.teams == [teams[1]])
        #expect(store.answer("", second).words.hasPrefix(teams[1].shortName))
        // A league isn't a missing team, and a prediction isn't a fact.
        #expect(store.understand("What about La Liga?", question(.fixtures, "La Liga"), after: first)?.league == .laLiga)
        #expect(store.answer("", try #require(store.understand("Who will win the league?", question(.form), after: first))).context == nil)
    }

    @Test func hiddenScoresStayHiddenInAnswers() async throws {
        let store = await sampleStore()
        store.hidesScores = true
        let done = try #require(store.todaysMatches.first { $0.isFinished && !$0.events.isEmpty })
        for topic in [Question.Topic.results, .scorers, .cards, .stats, .form] {
            let answer = store.answer("", Answer.Context(topic: topic, teams: [done.home]))
            #expect(answer.words.contains("hidden") && answer.stats.isEmpty)
            for event in done.events { if let player = event.player { #expect(!answer.words.contains(player)) } }
        }
    }

    @Test func mutingIsKeptForOneMatchAndCanBeUndone() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = await sampleStore(defaults)
        let live = try #require(store.liveMatches.first), other = try #require(store.liveMatches.last)
        store.setMuted(live.id, true)
        #expect(store.isMuted(live) && (other == live || !store.isMuted(other)))
        #expect(ScoreStore(provider: SampleScoreProvider(), defaults: defaults).isMuted(live))
        store.setMuted(live.id, false)
        #expect(!ScoreStore(provider: SampleScoreProvider(), defaults: defaults).isMuted(live))
    }

    /// A match that goes from 0–0 to 1–0.
    private actor OneGoal: ScoreProvider {
        var goals = 0
        func score() { goals += 1 }
        func matches(in league: League, on day: Date) async throws -> [Match] {
            func team(_ id: String) -> Team { Team(id: id, name: id, shortName: id, abbreviation: id, logo: nil) }
            return league == .premierLeague ? [Match(id: "m", league: league, kickoff: .now.addingTimeInterval(-60), home: team("home"), away: team("away"), homeScore: goals,
                                                    awayScore: 0, shootout: nil, phase: .live(clock: "9'"), venue: nil, events: [])] : []
        }
        func matches(in league: League, monthOf date: Date) async throws -> [Match] { [] }
        func table(of league: League) async throws -> [Standing] { [] }
        func leaders(of league: League) async throws -> Leaders { Leaders(scorers: [], assists: []) }
        func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
    }

    @Test func mutedMatchesSendNothing() async throws {
        let provider = OneGoal(), store = ScoreStore(provider: provider, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var alerts: [MatchAlert] = []
        store.onAlert = { alerts.append($0) }
        await store.refreshAll()
        store.toggleFollow(try #require(store.match("m")).away)
        await provider.score()
        await store.refreshAll()
        #expect(alerts.count == 1)
        #expect(store.crestTeam(for: try #require(alerts.first)).id == "home") // Whoever scored, even against your team.
        store.setMuted("m", true)
        await provider.score()
        await store.refreshAll()
        #expect(alerts.count == 1)
        store.setMuted("m", false)
        await provider.score()
        await store.refreshAll()
        #expect(alerts.count == 2) // The goal missed while muted isn't sent late.
        #expect(alerts.last?.match.homeScore == 3)
    }

    @Test func alertsCarryTheCrestAndMuteButton() throws {
        let team = Team(id: "a", name: "A", shortName: "A", abbreviation: "A", logo: nil)
        let match = Match(id: "m", league: .premierLeague, kickoff: .now, home: team, away: team, homeScore: 1, awayScore: 0, shootout: nil, phase: .live(clock: "9'"), venue: nil, events: [])
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(output))
        let goal = Notifier.content(for: MatchAlert(kind: .goal, match: match, title: "Goal", body: ""), crest: file, isSample: false)
        #expect(goal.attachments.count == 1 && goal.categoryIdentifier == "match")
        let end = Notifier.content(for: MatchAlert(kind: .fullTime, match: match, title: "End", body: ""), crest: nil, isSample: false)
        #expect(end.attachments.isEmpty && end.categoryIdentifier.isEmpty)
    }
}
