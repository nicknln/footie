import Foundation
import Testing
@testable import FootballScores

@MainActor
struct AskNumbersTests {
    /// Six clubs with easy numbers, one of them in another league, and two scorers.
    private actor SmallLeague: ScoreProvider {
        static func team(_ name: String) -> Team { Team(id: name, name: name, shortName: name, abbreviation: name, logo: nil) }
        func matches(in league: League, on day: Date) async throws -> [Match] { [] }
        func matches(in league: League, monthOf date: Date) async throws -> [Match] { [] }
        func table(of league: League) async throws -> [Standing] {
            func line(_ name: String, _ rank: Int, _ won: Int, _ drawn: Int, _ lost: Int, _ scored: Int, _ conceded: Int) -> Standing {
                Standing(team: Self.team(name), rank: rank, played: 10, goalDifference: scored - conceded, points: won * 3 + drawn, won: won, drawn: drawn, lost: lost, goalsFor: scored)
            }
            if league == .championship { return [line("Zulus", 1, 9, 1, 0, 30, 5)] }
            guard league == .premierLeague else { return [] }
            let top = [line("Alpha", 1, 8, 1, 1, 20, 9), line("Bravo", 2, 6, 2, 2, 25, 12), line("Delta", 3, 6, 2, 2, 15, 6)]
            let middle = (4...17).map { line("Middle\($0)", $0, 4, 1, 5, 10, 11) }
            return top + middle + [line("Golf", 18, 2, 2, 6, 9, 20), line("Hotel", 19, 1, 2, 7, 8, 26), line("India", 20, 0, 1, 9, 4, 30)]
        }
        func leaders(of league: League) async throws -> Leaders {
            guard league == .premierLeague else { return Leaders(scorers: [], assists: []) }
            func player(_ id: String, _ name: String, _ value: Int) -> Leader { Leader(id: id, name: name, teamID: "Alpha", teamName: "Alpha", value: value) }
            return Leaders(scorers: [player("1", "Erling Striker", 15), player("2", "Dominic Two-Names", 9)], assists: [player("3", "Pass Master", 7), player("2", "Dominic Two-Names", 2)])
        }
        func squad(of team: Team, in league: League) async throws -> [Player] {
            let names = ["Alpha": ["Erling Haaland", "Gabriel Jesus"], "Bravo": ["Bukayo Saka", "Gabriel Martinelli"], "Zulus": ["Harry Kane"]][team.id] ?? []
            return names.map { Player(id: $0, name: $0, team: team) }
        }
        func detail(of match: Match) async throws -> MatchDetail { MatchDetail(stats: [], city: nil, attendance: nil) }
    }

    private func store() async -> ScoreStore {
        let store = ScoreStore(provider: SmallLeague(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        for league in League.allCases { await store.loadLeaders(of: league) }
        return store
    }

    /// Asks with the model at its least helpful, thinking everything is about a result.
    private func ask(_ store: ScoreStore, _ text: String, after earlier: Answer? = nil, _ topic: Question.Topic = .results) throws -> Answer {
        store.answer(text, try #require(store.understand(text, Question(teams: [], topic: topic, when: .anyTime), after: earlier?.context)))
    }

    @Test(arguments: [
        ("What team does Erling Harland play for?", "Erling Haaland plays for Alpha."),
        ("who does haaland play for", "Erling Haaland plays for Alpha."),
        ("Which club is Holland playing for?", "Erling Haaland plays for Alpha."),
        ("Where does Bukayo Saka play?", "Bukayo Saka plays for Bravo."),
        ("What's Saka's team?", "Bukayo Saka plays for Bravo."),
        ("What team is Harry Kane on?", "Harry Kane plays for Zulus."),
        ("Does Saka play for Alpha?", "No. Bukayo Saka plays for Bravo."),
        ("Is Saka playing for Bravo?", "Yes. Bukayo Saka plays for Bravo."),
        ("Who does Gabriel play for?", "Gabriel Jesus plays for Alpha and Gabriel Martinelli plays for Bravo."),
        ("Who does Buka Saka play for?", "Bukayo Saka plays for Bravo."),
        ("Who does Tom Nobody play for?", "I couldn't find Tom Nobody in the squads of your four leagues."),
        ("Who does Marcus Kane play for?", "I couldn't find Marcus Kane"),
    ])
    func playersHaveClubs(question: String, expected: String) async throws {
        let answer = try #require(await store().clubAnswer(question, after: nil))
        #expect(answer.words.hasPrefix(expected))
    }

    @Test(arguments: ["What team do Alpha play next?", "Where do Alpha play?", "What team is third?", "Which team is top of the league?", "Where is the match played?", "Which team has scored the most goals?", "Who do they play next?"])
    func otherQuestionsAreNotAboutPlayers(question: String) async {
        #expect(await store().clubAnswer(question, after: nil) == nil)
    }

    @Test func playerQuestionsCarryOn() async throws {
        let store = await store()
        let first = try #require(await store.clubAnswer("Who does Haaland play for?", after: nil))
        #expect(await store.clubAnswer("What about Saka?", after: first.context)?.words == "Bukayo Saka plays for Bravo.")
        #expect(try ask(store, "Where are they in the table?", after: first, .tablePosition).words.hasPrefix("Alpha are 1st"))
        let scorer = try ask(store, "How many goals has Erling Stryker scored?")
        #expect(scorer.words.hasPrefix("Erling Striker has 15 goals"))
        #expect(try ask(store, "How many assists does he have?", after: scorer).words.hasPrefix("Erling Striker has"))
        #expect(try ask(store, "Where are they in the table?", after: scorer, .tablePosition).words.hasPrefix("Alpha are 1st"))
    }

    @Test(arguments: [
        ("How many points apart are Alpha and Golf?", "Alpha are 17 points ahead of Golf. Alpha are 1st with 25, and Golf are 18th with 8."),
        ("How many points between Golf and Alpha?", "Alpha are 17 points ahead of Golf."),
        ("How far behind Alpha are Bravo?", "Alpha are 5 points ahead of Bravo."),
        ("How many points are Golf off the top?", "Alpha are 17 points ahead of Golf."),
        ("Is Golf above Bravo?", "No. Bravo are 12 points ahead of Golf."),
        ("Are Alpha higher than Bravo?", "Yes. "),
        ("Who is higher, Delta or Bravo?", "Bravo and Delta are level on 20 points."),
        ("How many points do Golf need to catch Bravo?", "Golf need 12 points to draw level with Bravo, if Bravo don't add to their 20. That's at least 4 wins."),
        ("How many points do Alpha have?", "Alpha have 25 points from 10 matches, and are 1st in the Premier League."),
        ("How many games have Golf won?", "Golf have won 2 of their 10 league matches."),
        ("How many goals have Bravo conceded?", "Bravo have conceded 12 goals in 10 league matches."),
        ("What's Hotel's goal difference?", "Hotel have a goal difference of −18."),
        ("How many games do Alpha have left?", "Alpha have 28 league matches left."),
        ("Who is third in the Premier League?", "Delta are 3rd"),
        ("Who's in the relegation zone?", "India are in the relegation places. Middle17 are 5 points above them."),
        ("Who is bottom of the table?", "India are bottom"),
        ("Who are the top four?", "The top 4 in the Premier League are Alpha, Bravo, Delta"),
        ("Which team has scored the most goals?", "Bravo have scored the most goals in the Premier League, with 25."),
        ("Who has the best defence?", "Delta have conceded the fewest goals in the Premier League, with 6."),
        ("Who has the worst defence?", "India have conceded the most goals in the Premier League, with 30."),
        ("Which team has lost the most games?", "India have lost the most matches in the Premier League, with 9."),
        ("How many goals has Striker scored?", "Erling Striker has 15 goals in the Premier League, more than anyone else."),
        ("Has Striker scored more than Two-Names?", "Yes. "),
        ("How many assists does Two-Names have?", "Dominic Two-Names has 2 assists in the Premier League."),
        ("How many goals has Jamie Unknown scored?", "Jamie Unknown isn't among the leading players"),
        ("how many assists does saka have", "Saka isn't among the leading players"),
        ("How far are Hotel from safety?", "In the relegation places, 8 points from safety"),
        ("How close are Middle9 to the top four?", "Middle4"),
        ("How many points have Alpha and Bravo got between them?", "Alpha have 25 and Bravo have 20. That's 45 points between them."),
        ("how many more points do Alpha have than Golf", "Alpha are 17 points ahead of Golf."),
        ("What's the gap between first and second?", "Alpha are 5 points ahead of Bravo."),
        ("Are Bravo top?", "Bravo are 2nd in the Premier League with 20 points."),
        ("How many points apart are Alpha and Zulus?", "so they can't be compared."),
    ])
    func numbersComeFromTheTable(question: String, expected: String) async throws {
        let answer = try ask(await store(), question)
        #expect(answer.words.contains(expected), "\(answer.words)")
    }

    @Test func comparisonsCarryOn() async throws {
        let store = await store()
        let place = try ask(store, "Where are Golf in the table?", .tablePosition)
        let ahead = try ask(store, "how far ahead are Bravo?", after: place)
        #expect(ahead.words.hasPrefix("Bravo are 12 points ahead of Golf."))
        #expect(try ask(store, "and Alpha?", after: ahead).words.hasPrefix("Alpha are 17 points ahead of Golf."))
        let goals = try ask(store, "How many goals have Golf conceded?", after: ahead)
        #expect(try ask(store, "what about Hotel", after: goals).words.contains("conceded 26 goals"))
        #expect(try ask(store, "how many points do they have?", after: goals).words.hasPrefix("Golf have 8 points"))
    }

    /// Better to say so than to answer something else.
    @Test func unclearQuestionsSaySo() async throws {
        let store = await store()
        for question in ["How old are Alpha?", "How much did it cost?", "How far is it?"] {
            let answer = try ask(store, question)
            #expect(answer.words.contains("not sure") && !answer.suggestions.isEmpty && answer.matches.isEmpty, "\(question): \(answer.words)")
        }
        #expect(try ask(store, "who will win the league").words.contains("can't predict"))
        #expect(try ask(store, "When do Alpha play Bravo?", .fixtures).words.contains("No match between Alpha and Bravo"))
    }

    private func ask(_ store: ScoreStore, _ text: String, _ topic: Question.Topic) throws -> Answer { try ask(store, text, after: nil, topic) }
}
