import Foundation
import FoundationModels

// Questions typed in the toolbar, and follow-ups to them. The model only works out what is being asked.
// Every match, place and number in an answer is looked up and worded by the app.

@Generable
struct Question {
    @Generable enum Topic: Equatable {
        case fixtures, results, live, scorers, cards, stats, kickoffTime, venue, tablePosition, wholeTable, topScorers, topAssists, form, comparison, teamTotal, tablePlace, bestTeam, playerTotal, somethingElse
    }
    @Generable enum When: Equatable { case anyTime, today, tomorrow, yesterday, thisWeekend, lastWeekend }

    @Guide(description: "Football teams named in the question, by their usual short name. Empty if none are named. Never a player.") var teams: [String]
    @Guide(description: """
        What is wanted. fixtures: matches still to come, or who a team plays next. results: matches already played, or how a team got on. \
        live: matches being played now. scorers: who scored in a match. cards: who was booked or sent off. stats: possession, shots, corners, fouls. \
        kickoffTime: what time a match starts. venue: where a match is played. tablePosition: where one team is in the league. \
        wholeTable: the league table, or who is top or bottom. topScorers: players with the most goals. topAssists: players with the most assists. \
        form: whether a team is playing well. comparison: points between two teams, or which is higher. \
        teamTotal: a team's points, wins, or goals scored or conceded this season. tablePlace: which team is in a place, such as third. \
        bestTeam: which team has the best attack, defence or most wins. playerTotal: goals or assists of a named player. somethingElse: predictions, transfers, news, history, opinions, or not football
        """) var topic: Topic
    @Guide(description: "The time the question names. anyTime if it doesn't name one.") var when: When
}

struct Answer: Equatable {
    /// What a follow-up such as "and who scored?" refers to.
    struct Context: Equatable {
        var topic = Question.Topic.somethingElse
        var teams: [Team] = []
        var league: League?
        var when = Question.When.anyTime
        /// What a question about numbers is counting, and which teams or players it's about.
        var figure: Figure?
        var places: Places?
        var players: [Leader] = []
        /// A player named in the question who isn't on the feed's lists.
        var unlisted: String?
        /// The player whose club was asked about.
        var player: Player?
        var wantsHighest = true
        var isCombined = false
        /// Whether two teams are named because they play each other.
        var isMeeting = false
        /// The one match being talked about, if there is one.
        var match: Match?
        /// "Last win", "last defeat", "last home game".
        var outcome: MatchResult?
        var isHome: Bool?
    }

    let words: String
    var matches: [Match] = []
    var standings: [Standing] = []
    var leaders: [Leader] = []
    var stats: [MatchDetail.Stat] = []
    /// Nil if the question wasn't understood, which leaves the one before it to follow on from.
    var context: Context?
    var suggestions: [String] = []
}

/// Text reduced to plain lower-case words, for finding names in it.
struct Words {
    private(set) var text: String

    init(_ text: String) {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "'s", with: "")
        self.text = " " + plain.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ") + " "
    }

    func has(_ phrases: String...) -> Bool { phrases.contains { text.contains(" \($0) ") } }
    func starts(with phrases: String...) -> Bool { phrases.contains { text.hasPrefix(" \($0) ") } }
    /// Itself as a phrase to look for.
    var phrase: String { text.trimmingCharacters(in: .whitespaces) }
    var count: Int { text.split(separator: " ").count }

    /// Finds a name and takes it out, so "Real" isn't found again in "Real Betis".
    mutating func take(_ name: String) -> Bool {
        let name = Words(name).text
        guard name.count > 4, let range = text.range(of: name) else { return false }
        text.replaceSubrange(range, with: " , ")
        return true
    }
}

extension Match {
    /// A player's goals in one match.
    struct Scorer: Identifiable {
        let name: String
        let team: Team
        var minutes: [String]
        var id: String { "\(team.id) \(name)" }
    }

    /// Everyone who scored, the home side's first and otherwise in order.
    var scorers: [Scorer] {
        var list: [Scorer] = []
        for team in [home, away] {
            for goal in events.filter({ $0.isGoal && $0.teamID == team.id }).sorted(by: { $0.order < $1.order }) {
                let new = Scorer(name: goal.player ?? "Unnamed player", team: team, minutes: [goal.minute + (goal.kind == .penalty ? " pen" : goal.kind == .ownGoal ? " own goal" : "")])
                if let index = list.firstIndex(where: { $0.id == new.id }) { list[index].minutes += new.minutes } else { list.append(new) }
            }
        }
        return list
    }
}

extension ScoreStore {
    /// The latest answer's follow-ups, without what has already been asked about its match.
    var openSuggestions: [String] {
        guard let answer = asked?.answer else { return [] }
        guard let context = answer.context else { return answer.suggestions }
        let done = conversation.compactMap(\.answer?.context).filter { $0.match != nil && $0.match?.id == context.match?.id }.map(\.topic)
        let topics: [String: Question.Topic] = ["Who scored?": .scorers, "What were the stats?": .stats, "Was anyone sent off?": .cards]
        return answer.suggestions.filter { topics[$0].map(done.contains) != true }
    }

    private static let nicknames = [
        "spurs": "Tottenham Hotspur", "wolves": "Wolverhampton Wanderers", "man u": "Manchester United", "man utd": "Manchester United", "man united": "Manchester United",
        "man city": "Manchester City", "barca": "Barcelona", "forest": "Nottingham Forest", "villa": "Aston Villa", "real": "Real Madrid", "atleti": "Atlético Madrid",
        "palace": "Crystal Palace", "gunners": "Arsenal", "toffees": "Everton", "magpies": "Newcastle United", "seagulls": "Brighton & Hove Albion",
        "cottagers": "Fulham", "hammers": "West Ham United", "blades": "Sheffield United", "owls": "Sheffield Wednesday", "black cats": "Sunderland",
        "tractor boys": "Ipswich Town", "baggies": "West Bromwich Albion", "west brom": "West Bromwich Albion", "qpr": "Queens Park Rangers",
    ]

    /// Words in many clubs' names, which don't identify one.
    private static let sharedNames: Set<String> = ["city", "town", "united", "real", "athletic", "county", "rovers", "albion", "wanderers", "club", "deportivo"]

    /// Every team in a table or a loaded match.
    private var allTeams: [Team] {
        let playing = League.allCases.flatMap { matches(in: $0) }.flatMap { [$0.home, $0.away] }
        return Array(Set(playing + tables.values.joined().map(\.team)))
    }

    /// The teams named in some text, in the order they appear.
    func teams(namedIn text: String) -> [Team] {
        var names: [String: Team] = [:]
        for team in allTeams { for name in [team.name, team.shortName] { names[name] = team } }
        for (nickname, name) in Self.nicknames { if let team = names[name] { names[nickname] = team } }
        var words = Words(text)
        let order = words.text
        let found = names.sorted { ($0.key.count, $0.key) > ($1.key.count, $1.key) }.filter { words.take($0.key) }
        var seen: Set<Team.ID> = []
        return found.sorted { (order.range(of: Words($0.key).text)?.lowerBound ?? order.endIndex) < (order.range(of: Words($1.key).text)?.lowerBound ?? order.endIndex) }
            .map(\.value).filter { seen.insert($0.id).inserted }
    }

    private static func league(namedIn words: Words) -> League? {
        if words.has("champions league", "ucl") { return .championsLeague }
        if words.has("premier league", "prem", "epl", "premiership") { return .premierLeague }
        if words.has("championship") { return .championship }
        return words.has("la liga", "laliga", "spanish league") ? .laLiga : nil
    }

    // MARK: Understanding

    func answer(_ text: String, after earlier: Answer.Context? = nil) async -> Answer {
        if let answer = await clubAnswer(text, after: earlier) { return answer }
        guard AppleAI.shared.isAvailable else {
            return Answer(words: "Asking needs Apple Intelligence, which you can turn on in System Settings.")
        }
        await loadPlayers(for: text)
        let session = LanguageModelSession(instructions: "Work out what a question typed into a football scores app is asking for. Today is \(today.formatted(.dateTime.weekday(.wide).day().month(.wide).year())).")
        var prompt = text
        if let earlier, !earlier.teams.isEmpty {
            prompt = "The question before was about \(earlier.teams.map(\.shortName).formatted(.list(type: .and))).\nQuestion: \(text)"
        }
        guard let asked = try? await session.respond(to: prompt, generating: Question.self, options: GenerationOptions(samplingMode: .greedy)).content else {
            return Answer(words: "That couldn't be worked out. Try naming a team.")
        }
        guard let context = understand(text, asked, after: earlier) else { return Self.unknownTeam(asked, in: text) }
        await load(for: context)
        return answer(text, context)
    }

    /// The lists of leading players, so that one can be recognised by name.
    private func loadPlayers(for text: String) async {
        let words = Words(text)
        guard Self.mayNamePlayer(words) else { return }
        let league = Self.league(namedIn: words) ?? teams(namedIn: text).first.flatMap { mainLeague(of: $0.id) }
        await withTaskGroup(of: Void.self) { group in
            for league in league.map({ [$0] }) ?? League.allCases { group.addTask { await self.loadLeaders(of: league) } }
        }
    }

    private static func unknownTeam(_ asked: Question, in text: String) -> Answer {
        let names = asked.teams.formatted(.list(type: .or))
        if mayNamePlayer(Words(text)) { return Answer(words: "\(names) isn't among the leading players this app has numbers for.", suggestions: ["Who's the top scorer?", "Who has the most assists?"]) }
        return Answer(words: "No team called \(names) was found in your four leagues.")
    }

    /// Settles what is being asked. The model can misread the topic, invent a time or repeat a team from
    /// before, so anything the words themselves make plain is taken from them. Nil if a named team isn't known.
    func understand(_ text: String, _ asked: Question, after earlier: Answer.Context? = nil) -> Answer.Context? {
        let words = Words(text)
        var context = Answer.Context(topic: Self.topic(in: words) ?? asked.topic, teams: teams(namedIn: text), league: Self.league(namedIn: words))
        if ["today", "tonight", "tomorrow", "yesterday", "weekend", "saturday", "sunday"].contains(where: { words.has($0) }) { context.when = asked.when }
        if words.has("today", "tonight") { context.when = .today } else if words.has("tomorrow") { context.when = .tomorrow } else if words.has("yesterday") { context.when = .yesterday }

        if context.teams.isEmpty, words.has("my team", "my teams", "our", "we") { context.teams = followedTeamList }
        if let numbers = numbers(in: text, words, context, after: earlier) { return numbers }
        let hadTeams = !context.teams.isEmpty
        if context.teams.isEmpty {
            // Misspelt, or a nickname the app doesn't list. One that shares nothing with the question was made up.
            let written = words.text.split(separator: " ")
            for name in asked.teams {
                let plain = Words(name).text.split(separator: " ")
                guard Self.league(namedIn: Words(name)) == nil, plain.contains(where: { part in part.count > 3 && written.contains { $0.prefix(3) == part.prefix(3) } }) else { continue }
                let known = teams(namedIn: name)
                if !known.isEmpty { context.teams += known; continue }
                let close = allTeams.first { team in plain.contains { $0.count > 3 && !Self.sharedNames.contains(String($0)) && Words(team.name).text.contains(" \($0.prefix(4))") } }
                guard let close else {
                    // In a question about a table or a list, it was more likely "bottom" or a player's name.
                    if [.wholeTable, .topScorers, .topAssists, .somethingElse].contains(context.topic) { continue }
                    return nil
                }
                context.teams.append(close)
            }
        }

        if !hadTeams, !context.teams.isEmpty, let numbers = numbers(in: text, words, context, after: earlier) { return numbers }

        context.isMeeting = context.teams.count == 2 && Self.isAboutMeeting(words)

        // "Last win" means the latest match they won. "Did they win last weekend?" means whichever was played then.
        if words.has("last", "latest", "recent", "previous"), context.when == .anyTime, !words.starts(with: "did"), context.topic != .topScorers, context.topic != .topAssists {
            if words.has("win", "won", "victory", "beat", "winning") { context.outcome = .win }
            if words.has("draw", "drew", "drawn") { context.outcome = .draw }
            if words.has("lose", "lost", "defeat", "loss", "beaten") { context.outcome = .loss }
            if words.has("home") { context.isHome = true } else if words.has("away") { context.isHome = false }
            if context.outcome != nil || context.isHome != nil, Self.topic(in: words) == nil { context.topic = .results }
        }

        settle(&context, words)
        guard let earlier else { return context }
        let isWhatAbout = words.starts(with: "what about", "how about", "and", "and what about")
        let refersBack = isWhatAbout || words.has("they", "them", "their", "that", "it", "this match", "that match", "that game", "then", "there", "those")
        let namesNothing = context.teams.isEmpty && context.league == nil
        // "What about Spurs?" asks the same thing again.
        if isWhatAbout, Self.topic(in: words) == nil, words.count <= 6 || context.topic == .somethingElse {
            context.topic = earlier.topic
            if context.when == .anyTime { context.when = earlier.when }
            context.figure = earlier.figure
            context.places = earlier.places
            context.wantsHighest = earlier.wantsHighest
            // "How far apart are Fulham and Leeds?" then "and Everton?" compares Everton with Fulham.
            if earlier.topic == .comparison, context.teams.count == 1, let first = earlier.teams.first, first != context.teams[0] { context.teams = [first] + context.teams }
            if context.outcome == nil, context.isHome == nil { context.outcome = earlier.outcome; context.isHome = earlier.isHome }
        }
        let needsSubject: Set<Question.Topic> = [.scorers, .cards, .stats, .kickoffTime, .venue, .tablePosition, .form]
        if namesNothing, refersBack || needsSubject.contains(context.topic) || context.outcome != nil || context.isHome != nil {
            context.teams = earlier.teams
            context.match = earlier.match
            if context.teams.isEmpty { context.league = earlier.league }
        } else if namesNothing, [.wholeTable, .topScorers, .topAssists].contains(context.topic) {
            context.league = earlier.league ?? earlier.teams.first.flatMap { mainLeague(of: $0.id) }
        } else if let match = earlier.match, !context.teams.isEmpty, context.teams.allSatisfy({ match.involves([$0.id]) }), [.scorers, .cards, .stats].contains(context.topic) {
            context.match = match // "How many shots did Brighton have?" after hearing about their match.
        }
        return context
    }

    /// "When do Fulham play Leeds?", but not "When do Fulham and Leeds play next?"
    private static func isAboutMeeting(_ words: Words) -> Bool {
        if words.has("against", "v", "vs", "versus", "each other", "meet", "met", "beat", "face", "again") { return true }
        let playsSomeone = #" (play|plays|played|playing) (?!next|on|at|in|today|tomorrow|this|last|yesterday|and)"#
        return words.text.range(of: playsSomeone + "[a-z]", options: .regularExpression) != nil
    }

    /// Catches the model choosing a list of matches for a question that isn't about one, or numbers for one without any.
    private func settle(_ context: inout Answer.Context, _ words: Words) {
        switch context.topic {
        case .comparison: context.topic = context.teams.isEmpty ? .somethingElse : context.teams.count > 1 ? .comparison : .tablePosition
        case .teamTotal, .bestTeam, .playerTotal: context.topic = .somethingElse
        case .tablePlace: context.topic = .wholeTable
        case .results, .fixtures, .live, .form:
            if words.starts(with: "are", "is"), words.has("top", "bottom"), !context.teams.isEmpty { context.topic = .tablePosition; return }
            let isNumber = words.has("how many", "how much", "how far", "how old", "how long", "how tall")
            if isNumber, context.topic != .form, !words.has("matches", "games", "fixtures", "results", "goals", "score", "win by", "lose by") { context.topic = .somethingElse }
        default: break
        }
    }

    /// Topics that are plain from the words, which the model sometimes gets wrong.
    private static func topic(in words: Words) -> Question.Topic? {
        if words.has("will win", "will finish", "going to win", "gonna win", "predict", "prediction", "win the league", "win the title") { return .somethingElse }
        if words.has("assists", "assist", "assisted") { return .topAssists }
        if words.has("top scorer", "top scorers", "top goalscorer", "leading scorer", "golden boot", "most goals", "scored the most") { return .topScorers }
        if words.has("who scored", "goalscorers", "scorers", "who got the goals", "who got the goal") { return .scorers }
        if words.has("sent off", "red card", "red cards", "yellow card", "yellow cards", "booked", "cards", "bookings") { return .cards }
        if words.has("possession", "shots", "corners", "fouls", "passes", "stats", "statistics", "saves", "offsides") { return .stats }
        if words.has("what time", "kick off", "kick-off", "kickoff") { return .kickoffTime }
        if words.has("stadium", "ground", "venue") || words.text.contains(" where ") && words.has("playing", "played", "play") { return .venue }
        if words.has("safety", "from relegation", "from the relegation", "above relegation", "above the relegation") { return .tablePosition }
        if words.has("league table", "standings", "bottom of the", "top of the") { return .wholeTable }
        return nil
    }

    // MARK: Looking up

    private func load(for context: Answer.Context) async {
        if context.outcome != nil || context.isHome != nil {
            for team in context.teams { if let league = mainLeague(of: team.id) { await loadSeason(of: league) } }
        }
        switch context.topic {
        case .teamTotal where context.isHome != nil: break
        case .topScorers, .topAssists:
            if let team = context.teams.first, let league = mainLeague(of: team.id) { await loadSeason(of: league) }
            await loadLeaders(of: league(for: context))
        case .stats:
            if let match = subject(of: context), match.hasScore, !hasFinalDetail(of: match) { await loadDetail(of: match) }
        default: break
        }
    }

    func askedLeague(_ context: Answer.Context) -> League { league(for: context) }

    private func league(for context: Answer.Context) -> League {
        context.league ?? context.teams.first.flatMap { mainLeague(of: $0.id) } ?? followedTeamList.first.flatMap { mainLeague(of: $0.id) } ?? .premierLeague
    }

    private func isIn(_ when: Question.When, _ match: Match) -> Bool {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: match.kickoff)).day ?? 0
        // On a Sunday, "this weekend" is the one that's nearly over.
        let weekday = calendar.component(.weekday, from: today), untilSaturday = weekday == 1 ? -1 : 7 - weekday
        return switch when {
        case .anyTime: true
        case .today: days == 0
        case .tomorrow: days == 1
        case .yesterday: days == -1
        case .thisWeekend: (untilSaturday...untilSaturday + 1).contains(days)
        case .lastWeekend: (untilSaturday - 7...untilSaturday - 6).contains(days)
        }
    }

    /// Loaded matches that fit, soonest first. Two teams means the matches between them if there are any.
    private func matches(for context: Answer.Context, where fits: (Match) -> Bool) -> [Match] {
        let found = League.allCases.filter { context.league == nil || $0 == context.league }.flatMap { matches(in: $0) }.filter {
            (context.teams.isEmpty || $0.involves(Set(context.teams.map(\.id)))) && isIn(context.when, $0) && fits($0)
        }.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
        guard context.teams.count == 2 else { return found }
        // "When do Fulham play Leeds?" is only about the two of them.
        let between = found.filter { $0.involves([context.teams[0].id]) && $0.involves([context.teams[1].id]) }
        return between.isEmpty && !context.isMeeting ? found : between
    }

    private static func isComing(_ match: Match) -> Bool { match.phase == .scheduled && match.kickoff > .now }

    /// The match a question about one match means: the one being talked about, or the team's current, latest or next.
    private func subject(of context: Answer.Context) -> Match? {
        if let match = context.match { return self.match(match.id) ?? match }
        guard !context.teams.isEmpty else { return nil }
        let isAhead = [.kickoffTime, .venue].contains(context.topic)
        let live = matches(for: context, where: \.isLive).first
        let last = matches(for: context, where: \.isFinished).last, next = matches(for: context, where: Self.isComing).first
        return live ?? (isAhead ? next ?? last : last ?? next)
    }

    // MARK: Answering

    func answer(_ text: String, _ context: Answer.Context) -> Answer {
        var context = context
        let words = Words(text), names = context.teams.map(\.shortName).formatted(.list(type: .and))
        func make(_ words: String, matches: [Match] = [], standings: [Standing] = [], leaders: [Leader] = [], stats: [MatchDetail.Stat] = [], next: [String]) -> Answer {
            Answer(words: words, matches: matches, standings: standings, leaders: leaders, stats: stats, context: context, suggestions: next)
        }
        func about(_ match: Match) -> [String] {
            match.hasScore ? ["Who scored?", "What were the stats?", "Was anyone sent off?", "Who do they play next?"] : ["Where are they in the table?", "Are they in good form?", "How did they get on last time?"]
        }

        switch context.topic {
        case .somethingElse:
            // Predictions, news and history are understood well enough, but aren't something the app knows.
            let isBeyond = Self.topic(in: words) == .somethingElse
            return unsure(context.teams, isBeyond ? "I can't predict that." : "I'm not sure I can answer that. I know about matches, scorers, cards, stats, tables and form.")

        case .comparison, .teamTotal, .tablePlace, .bestTeam, .playerTotal:
            return numbersAnswer(words, context)

        case .results where !context.teams.isEmpty && (context.outcome != nil || context.isHome != nil):
            return latest(&context)

        case .fixtures, .results, .live:
            let topic = context.topic
            var found = matches(for: context) { topic == .live ? $0.isLive : topic == .results ? $0.isFinished : Self.isComing($0) }
            if topic == .results {
                // "How did they get on?" during the match means the one being played.
                if !context.teams.isEmpty { found += matches(for: context, where: \.isLive) }
                found.reverse()
            }
            let wantsMany = words.has("results", "matches", "games", "fixtures", "all")
            if !context.teams.isEmpty, context.when == .anyTime, topic != .live, !wantsMany || words.has("next", "last", "latest") {
                let firsts = context.teams.compactMap { team in found.first { $0.involves([team.id]) } }
                found = found.filter(firsts.contains)
            }
            context.match = found.count == 1 ? found[0] : nil
            let time = switch context.when { case .anyTime: ""; case .today: " today"; case .tomorrow: " tomorrow"; case .yesterday: " yesterday"; case .thisWeekend: " this weekend"; case .lastWeekend: " last weekend" }
            let place = context.league.map { " in \($0.spokenName)" } ?? ""
            let kind = topic == .live ? "live match" : topic == .results ? "result" : "fixture"
            if found.isEmpty, context.isMeeting { return make("No \(topic == .results ? "recent " : "")match between \(names) is listed\(topic == .results ? "" : " before the end of next month").", next: ["How many points apart are they?"]) }
            if found.isEmpty { return make("No \(kind == "live match" ? "live matche" : kind)s\(names.isEmpty ? "" : " for \(names)")\(place)\(time).", next: names.isEmpty ? [] : ["Who do they play next?", "Where are they in the table?"]) }
            if let match = context.match { return make(sentence(for: match, about: context.teams.first), matches: found, next: about(match)) }
            let shown = Array(found.prefix(20)), count = found.count > 20 ? "The \(topic == .results ? "latest" : "next") 20" : "\(found.count)"
            return make("\(count) \(kind)\(kind.hasSuffix("h") ? "es" : "s")\(names.isEmpty ? "" : " for \(names)")\(place)\(time).", matches: shown, next: names.isEmpty ? ["Who's top of the table?"] : [])

        case .scorers, .cards, .stats, .kickoffTime, .venue:
            guard let match = subject(of: context) else {
                return Answer(words: names.isEmpty ? "Which match? Try naming a team." : "No matches for \(names) were found.", context: context)
            }
            let isNamed = context.match != nil
            context.match = match
            // Goals, cards and statistics all give the score away.
            if hides(match), ![.kickoffTime, .venue].contains(context.topic) {
                return make("Scores are hidden. Open the match and choose Show Score to find out.", matches: [match], next: ["Who do they play next?"])
            }
            return make(fact(context.topic, of: match, asked: words, isNamed: isNamed), matches: [match],
                        stats: context.topic == .stats && match.hasScore ? details[match.id]?.stats ?? [] : [], next: about(match))

        case .tablePosition, .wholeTable:
            let league = league(for: context)
            context.league = league
            guard let table = tables[league], !table.isEmpty else { return make("The table isn't available right now.", next: []) }
            let next = ["Who's the top scorer?", "Who has the most assists?"]
            // Without a team, only a question about the top is about the leaders.
            if context.topic == .tablePosition, context.teams.isEmpty, !words.has("top", "table", "leading", "leaders", "first", "winning") { return unsure([], "Which team do you mean?") }
            guard context.topic == .tablePosition, let team = context.teams.first else {
                context.teams = []
                if words.has("bottom") {
                    return make("\(table[table.count - 1].team.shortName) are bottom of \(league.spokenName) with \(Standing.points(table[table.count - 1].points)).", standings: Array(table.suffix(5)), next: next)
                }
                return make(answer(.leader(league)).words, standings: table, next: next)
            }
            let lines = table.filter { line in context.teams.contains { $0.id == line.id } }
            guard let line = lines.first else { return make("\(team.shortName) aren't in \(league.spokenName).", next: []) }
            if context.teams.count > 1 {
                return make(lines.map { "\($0.team.shortName) are \($0.rank.ordinal) with \(Standing.points($0.points))." }.joined(separator: " "), standings: lines, next: next)
            }
            return make(answer(.place(team)).words, standings: table.filter { abs($0.rank - line.rank) <= 2 }, next: ["Are they in good form?", "Who do they play next?"])

        case .topScorers, .topAssists:
            let isGoals = context.topic == .topScorers, league = league(for: context), noun = isGoals ? "goal" : "assist"
            context.league = league
            func total(_ value: Int) -> String { "\(value) \(noun)\(value == 1 ? "" : "s")" }
            var list = isGoals ? leaders[league]?.scorers ?? [] : leaders[league]?.assists ?? []
            let next = [isGoals ? "Who has the most assists?" : "Who's the top scorer?", "Who's top of the table?"]
            guard let team = context.teams.first else {
                guard let best = list.first else { return make("That list isn't available right now.", next: []) }
                context.players = [best]
                let level = list.filter { $0.value == best.value }.map(\.name).formatted(.list(type: .and))
                return make("\(level) \(list.count { $0.value == best.value } == 1 ? "has" : "have") the most \(noun)s in \(league.spokenName), with \(best.value).", leaders: Array(list.prefix(10)), next: next)
            }
            // The league's list only has its leading players, so a team's scorers are counted from its results.
            if isGoals, let counted = season(of: team.id, in: league)?.scorers, !counted.isEmpty {
                list = counted.map { Leader(id: $0.name, name: $0.name, teamID: team.id, teamName: team.shortName, value: $0.goals) }
            } else {
                list = list.filter { $0.teamID == team.id }
            }
            guard let best = list.first else { return make("None of \(team.shortName)'s players are among the league's leaders for \(noun)s.", next: next) }
            let level = list.filter { $0.value == best.value }.map(\.name)
            return make("\(level.formatted(.list(type: .and))) \(level.count == 1 ? "has" : "have") \(total(best.value)) for \(team.shortName) in \(league.spokenName)\(level.count == 1 ? "" : " each").", leaders: Array(list.prefix(5)), next: next)

        case .form:
            guard !context.teams.isEmpty else { return Answer(words: "Which team? Try naming one.", context: context) }
            let recent = context.teams.flatMap { results(of: $0.id).suffix(5) }
            if recent.contains(where: hides) { return make("Scores are hidden, so \(names)'s form is too.", next: ["Who do they play next?"]) }
            // "Yes." only fits a question such as "Are they in good form?"
            let isYesOrNo = words.has("good", "playing well", "doing well") && !words.starts(with: "how")
            let answers = context.teams.map { team in
                let said = answer(.form(team)).words
                return isYesOrNo ? said : said.range(of: "In their last").map { String(said[$0.lowerBound...]) } ?? said
            }
            let said = answers.count == 1 ? answers[0] : zip(context.teams, answers).map { "\($0.shortName): \($1)" }.joined(separator: " ")
            var verdict = ""
            if context.teams.count == 2, words.has("better", "best", "worse") {
                let taken = context.teams.map { team -> Int in
                    let last = results(of: team.id).suffix(5).map { $0.result(for: team.id) }
                    return last.count { $0 == .win } * 3 + last.count { $0 == .draw }
                }
                let better = context.teams[taken[0] > taken[1] ? 0 : 1].shortName
                verdict = taken[0] == taken[1] ? "There's nothing in it. " : "\(better) are in better form. "
            }
            return make(verdict + said, matches: context.teams.count == 1 ? recent.reversed() : [], next: ["Who do they play next?", "Where are they in the table?"])
        }
    }

    /// The latest league match that ended a certain way, or was at home or away.
    private func latest(_ context: inout Answer.Context) -> Answer {
        var said: [String] = [], found: [Match] = []
        let kind = [context.isHome.map { $0 ? "home" : "away" }, context.outcome.map { $0 == .win ? "win" : $0 == .draw ? "draw" : "defeat" } ?? "match"].compactMap(\.self).joined(separator: " ")
        for team in context.teams {
            guard let league = mainLeague(of: team.id), let points = season(of: team.id, in: league)?.points, !points.isEmpty else {
                said.append("\(team.shortName)'s results this season aren't available right now."); continue
            }
            let index = points.lastIndex { point in
                (context.outcome == nil || point.result == context.outcome) && (context.isHome == nil || (point.match.home.id == team.id) == context.isHome)
            }
            guard let index else { said.append("\(team.shortName) have had no league \(kind)s this season."); continue }
            let match = points[index].match, score = match.score(for: team.id), since = points.count - 1 - index
            found.append(match)
            if hides(match) { said.append("Scores are hidden. Open the match and choose Show Score to find out."); continue }
            let isHome = match.home.id == team.id
            var words = "\(team.shortName)'s last league \(kind) was \(max(score.own, score.other))–\(min(score.own, score.other)) \(context.isHome != nil ? "against" : isHome ? "at home to" : "away to") \(match.opponent(of: team.id).shortName) \(spokenDay(match.kickoff))."
            if context.outcome != nil, since > 0 { words += since == 1 ? " They've played once since." : " They've played \(since) league matches since." }
            said.append(words)
        }
        context.match = found.count == 1 ? found[0] : nil
        return Answer(words: said.joined(separator: " "), matches: found, context: context, suggestions: found.isEmpty ? ["Who do they play next?"] : ["Who scored?", "What were the stats?", "Was anyone sent off?", "Who do they play next?"])
    }

    /// One match in a sentence.
    private func sentence(for match: Match, about team: Team?) -> String {
        let when = spokenDay(match.kickoff), time = match.kickoff.formatted(date: .omitted, time: .shortened)
        if hides(match) { return "\(match.home.shortName) played \(match.away.shortName) \(when). Scores are hidden." }
        if match.isFinished { return "\(match.resultSentence.dropLast()) \(when)." }
        if match.isLive { return "\(match.home.shortName) \(match.homeScore)–\(match.awayScore) \(match.away.shortName), being played now." }
        guard let team, match.involves([team.id]) else { return "\(match.home.shortName) play \(match.away.shortName) \(when) at \(time)." }
        let isHome = match.home.id == team.id
        return "\(team.shortName) play \(match.opponent(of: team.id).shortName) \(isHome ? "at home" : "away") \(when) at \(time)."
    }

    private func fact(_ topic: Question.Topic, of match: Match, asked words: Words, isNamed: Bool) -> String {
        let title = "\(match.home.shortName) v \(match.away.shortName)"
        if topic == .kickoffTime || topic == .venue {
            let time = match.kickoff.formatted(date: .omitted, time: .shortened), when = spokenDay(match.kickoff)
            if topic == .venue {
                guard let venue = match.venue else { return "The ground for \(title) isn't listed yet." }
                return "\(title) \(match.phase == .scheduled ? "is" : match.isLive ? "is being played" : "was") at \(venue)\(match.isLive ? "" : " \(when)")."
            }
            return "\(title) \(match.phase == .scheduled ? "kicks" : "kicked") off \(when) at \(time)."
        }
        guard match.hasScore else { return "\(title) hasn't kicked off yet." }
        if topic == .stats {
            guard let stats = details[match.id]?.stats, !stats.isEmpty else { return "There are no statistics for \(title)." }
            // "possession" or "shots" picks out one line. Otherwise they are all listed.
            guard let stat = stats.first(where: { stat in stat.label.lowercased().split(separator: " ").contains { $0.count > 3 && words.has(String($0)) } }) else {
                return "The numbers from \(title):"
            }
            return "\(stat.label): \(match.home.shortName) \(stat.text(stat.home)), \(match.away.shortName) \(stat.text(stat.away))."
        }
        let wantsRed = words.has("sent off", "red card", "red cards")
        let events = match.events.filter { topic == .scorers ? $0.isGoal : $0.kind == .redCard || (!wantsRed && $0.kind == .yellowCard) }.sorted { $0.order < $1.order }
        // Which match it was matters, unless it's already being talked about.
        let day = isNamed || match.isLive ? "" : " \(spokenDay(match.kickoff))"
        guard !events.isEmpty else {
            if topic == .scorers, match.homeScore + match.awayScore > 0 { return "The scorers in \(title) aren't listed." }
            return "\(topic == .scorers ? "Nobody scored" : wantsRed ? "Nobody was sent off" : "There were no cards") in \(title)\(day)."
        }
        if topic == .scorers {
            if events.count == 1, let only = events.first, let player = only.player {
                return only.kind == .ownGoal ? "\(player)'s own goal was the only one\(day)." : "\(player) scored the only goal\(only.kind == .penalty ? ", a penalty" : "")\(day)."
            }
            return "\(events.count) goals in \(title)\(day)."
        }
        let sides = [match.home, match.away].compactMap { team -> String? in
            let own = events.filter { $0.teamID == team.id }
            guard !own.isEmpty else { return nil }
            var players: [(name: String, notes: [String])] = []
            for event in own {
                let kind = switch event.kind {  case .redCard where !wantsRed: " red"; default: "" }
                let name = event.player ?? "Unnamed player", note = event.minute + kind
                if let index = players.firstIndex(where: { $0.name == name }) { players[index].notes.append(note) } else { players.append((name, [note])) }
            }
            return "\(team.shortName): " + players.map { "\($0.name) (\($0.notes.joined(separator: ", ")))" }.joined(separator: ", ")
        }
        let intro = wantsRed ? "Sent off" : "Cards"
        return "\(intro) in \(title)\(day). \(sides.joined(separator: ". "))."
    }
}
