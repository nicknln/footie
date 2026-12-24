import Foundation

// Questions about numbers: how teams compare, what a team or player has, and who is where in a table.
// Everything is read from the words of the question and looked up in the table.

/// Something counted for every team in a table.
enum Figure: Equatable {
    case points, won, drawn, lost, scored, conceded, difference, played, left

    @MainActor init?(in words: Words) {
        if words.has("goal difference") { self = .difference }
        else if words.has("conceded", "concede", "let in", "goals against", "shipped", "defence", "defense", "defensive", "defensively") { self = .conceded }
        else if words.has("points", "point", "pts") { self = .points }
        else if words.has("left", "remaining", "still to play") { self = .left }
        else if words.has("drawn", "draws", "draw", "drew") { self = .drawn }
        else if words.has("lost", "losses", "defeats", "lose") { self = .lost }
        else if words.has("won", "wins", "win", "victories") { self = .won }
        else if words.has("goals", "scored", "attack", "goalscoring") { self = .scored }
        else if words.has("games", "matches"), words.has("played") { self = .played }
        else { return nil }
    }

    func value(_ line: Standing, teams: Int) -> Int {
        switch self {
        case .points: line.points
        case .won: line.won
        case .drawn: line.drawn
        case .lost: line.lost
        case .scored: line.goalsFor
        case .conceded: line.goalsFor - line.goalDifference
        case .difference: line.goalDifference
        case .played: line.played
        case .left: max(0, (teams - 1) * 2 - line.played)
        }
    }

    func text(_ value: Int) -> String { self == .difference && value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "\(value)" }

    /// The word beside the number in a list. Points are what a table shows anyway.
    var label: String? {
        switch self {
        case .points: nil
        case .won: "won"
        case .drawn: "drawn"
        case .lost: "lost"
        case .scored: "scored"
        case .conceded: "conceded"
        case .difference: "goal difference"
        case .played: "played"
        case .left: "left"
        }
    }

    /// "have won 3 of their 16 matches"
    func sentence(_ value: Int, played: Int) -> String {
        func count(_ word: String) -> String { "\(value) \(word)\(value == 1 ? "" : word.hasSuffix("match") ? "es" : "s")" }
        return switch self {
        case .points: "have \(count("point"))"
        case .won, .drawn, .lost: "have \(label ?? "") \(value == 0 ? "none" : "\(value)") of their \(played) league matches"
        case .scored: "have scored \(count("goal")) in \(played) league matches"
        case .conceded: "have conceded \(count("goal")) in \(played) league matches"
        case .difference: "have a goal difference of \(text(value))"
        case .played: "have played \(count("league match"))"
        case .left: "have \(count("league match")) left"
        }
    }
}

/// Part of a table.
enum Places: Equatable {
    case rank(Int), top(Int), bottom, relegation

    @MainActor init?(in words: Words) {
        if words.has("relegation", "relegated", "bottom three", "drop zone", "going down", "bottom 3") { self = .relegation; return }
        if words.has("bottom", "last place"), !words.has("from bottom") { self = .bottom; return }
        let numbers = ["three": 3, "four": 4, "five": 5, "six": 6, "ten": 10, "half": 10, "3": 3, "4": 4, "5": 5, "6": 6, "10": 10]
        for (word, number) in numbers where words.has("top \(word)") { self = .top(number); return }
        let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth",
                        "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth"]
        for (index, word) in ordinals.enumerated() where words.has(word, (index + 1).ordinal) { self = .rank(index + 1); return }
        for rank in 21...24 where words.has(rank.ordinal) { self = .rank(rank); return }
        if words.has("top of", "top spot", "leading the") { self = .rank(1); return }
        return nil
    }
}

extension ScoreStore {
    // MARK: Understanding

    /// Whether a question could be about a player's goals or assists.
    static func mayNamePlayer(_ words: Words) -> Bool { words.has("goals", "goal", "scored", "scorer", "assists", "assist", "assisted") }

    /// The leading players named in a question, by full name or surname.
    func players(namedIn text: String) -> [Leader] {
        var seen: Set<String> = []
        let words = Words(text)
        let all = leaders.values.flatMap { $0.scorers + $0.assists }.filter { seen.insert($0.id).inserted }
        let full = all.filter { words.has(Words($0.name).phrase) }
        if !full.isEmpty { return full }
        return all.filter { player in
            // "Calvert-Lewin" is two words here, and "van Dijk" is found by "Dijk".
            guard let surname = player.name.split(separator: " ").last.map({ Words(String($0)).phrase }), surname.count > 2 else { return false }
            return words.has(surname)
        }
    }

    /// The one leading player whose name is nearest to one that was misspelt or misheard.
    private func closest(to name: String) -> [Leader] {
        var seen: Set<String> = []
        let near = leaders.values.flatMap { $0.scorers + $0.assists }.filter { seen.insert($0.id).inserted }
            .compactMap { player in Player.distance(from: name, to: player.name).map { (player, $0) } }
        guard let best = near.map(\.1).min() else { return [] }
        let closest = near.filter { $0.1 == best }.map(\.0)
        return closest.count == 1 ? closest : []
    }

    /// The name in "How many goals has Jamie Vardy scored?", or nil if there isn't one.
    private static func playerAsked(in text: String) -> String? {
        let pattern = #"(?i)how many (?:league )?(?:goals|assists)(?: and assists)? (?:has|does|have) (.+?)(?: (?:scored|have|has|had|got|made|provided|this|in|so)\b.*)?[?.! ]*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern), let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let name = String(text[range])
        // "How many goals have been scored?" doesn't name anyone.
        guard !Words(name).has("been", "there", "a", "the", "each", "every", "he", "she", "we"), name.split(separator: " ").count <= 3 else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Works out a question about numbers, or nil if it isn't one.
    func numbers(in text: String, _ words: Words, _ context: Answer.Context, after earlier: Answer.Context?) -> Answer.Context? {
        var context = context
        let refersBack = words.has("they", "them", "their", "it")
        func done(_ topic: Question.Topic, _ change: (inout Answer.Context) -> Void = { _ in }) -> Answer.Context {
            context.topic = topic
            change(&context)
            return context
        }
        let isWhich = words.has("who", "which", "what team", "whose")
        let isCount = words.has("how many", "how much", "number of", "total", "what is", "what", "whats") || isWhich
        // A team's numbers in one match are statistics, not these.
        let isOneMatch = context.when != .anyTime || words.starts(with: "did") || words.has("against", "last", "that match", "this match", "that game", "this game", "did")

        // Players
        if Self.mayNamePlayer(words), !isOneMatch, context.teams.isEmpty || words.has("for") {
            var named = players(namedIn: text)
            let asked = Self.playerAsked(in: text)
            if named.isEmpty, let asked { named = closest(to: asked) }
            // "How many goals has he scored?" after hearing about a player.
            if named.isEmpty, words.has("he", "his", "him", "she", "her"), let name = earlier?.player?.name ?? earlier?.players.first?.name {
                named = closest(to: name)
                if named.isEmpty { return done(.playerTotal) { $0.unlisted = name } }
            }
            if !named.isEmpty { return done(.playerTotal) { $0.players = named; $0.teams = [] } }
            if context.teams.isEmpty, !refersBack, let name = asked { return done(.playerTotal) { $0.unlisted = name } }
        }

        if context.teams.count > 1, words.has("between them", "combined", "altogether"), let figure = Figure(in: words) {
            return done(.teamTotal) { $0.figure = figure; $0.isCombined = true }
        }

        // Two teams, or one compared with the team just talked about.
        let compares = words.has("apart", "gap", "behind", "ahead", "above", "below", "higher", "lower", "catch", "overtake", "clear of", "better", "worse", "closer to", "level with", "pass")
            || (words.has("between", "difference", "than") && words.has("points"))
        let isForm = words.has("form")
        var teams = context.teams
        if compares, !isForm {
            if teams.count == 1, let before = earlier?.teams, before.count == 1, before != teams, !words.has("top", "leaders", "relegation", "safety", "everyone") { teams = before + teams }
            if teams.isEmpty, !refersBack, words.has("first and second", "1st and 2nd", "the top two", "the top 2") { return done(.comparison) }
            if teams.isEmpty, refersBack, let before = earlier?.teams { teams = before }
            if teams.count > 1 { return done(.comparison) { $0.teams = teams; $0.figure = Figure(in: words).flatMap { $0 == .points || words.has("catch", "overtake", "pass") ? nil : $0 } } }
        }
        if teams.count == 1 || (teams.isEmpty && refersBack && earlier?.teams.count == 1) {
            let one = teams.first ?? earlier?.teams.first
            // "How close are Leeds to the top four?"
            if case .top(let count)? = Places(in: words) { return done(.comparison) { $0.teams = one.map { [$0] } ?? []; $0.places = .top(count) } }
            if words.has("off the top", "off top", "from the top", "from top", "behind the leaders", "off first", "behind the top", "catch the leaders") || (words.has("how far behind", "how many points behind") && !words.has("safety")) {
                return done(.comparison) { $0.teams = one.map { [$0] } ?? [] }
            }
        }

        // What a team has
        if let figure = Figure(in: words), isCount || words.has("more", "most", "fewer", "fewest"), !isOneMatch, !words.has("clear", "from safety", "top scorer") {
            if teams.isEmpty, refersBack, let before = earlier?.teams { teams = before }
            if !teams.isEmpty {
                return done(teams.count > 1 && figure == .points ? .comparison : .teamTotal) {
                    $0.teams = teams
                    $0.figure = teams.count > 1 && figure == .points ? nil : figure
                    $0.isHome = words.has("home") ? true : words.has("away") ? false : nil
                }
            }
        }
        guard teams.isEmpty, !refersBack else { return nil }

        // The best and worst of a league. "Who has scored the most goals?" means a player.
        let isTeam = words.has("team", "teams", "club", "clubs", "side", "sides", "attack", "defence", "defense", "conceded", "won", "lost", "drawn", "wins", "draws", "defeats", "losses", "points", "goal difference", "concede")
        if isTeam, let figure = Figure(in: words), words.has("most", "best", "fewest", "least", "worst", "highest", "lowest", "strongest", "weakest") {
            let isGoodHigh = ![.lost, .conceded].contains(figure)
            let wantsHigh = words.has("most", "highest") || (words.has("best", "strongest") && isGoodHigh) || (words.has("worst", "weakest") && !isGoodHigh)
            return done(.bestTeam) { $0.figure = figure; $0.wantsHighest = wantsHigh }
        }
        if isWhich || words.starts(with: "relegation", "the relegation", "bottom", "top"), !words.has("scorer", "scorers", "play", "playing", "half"), let places = Places(in: words) {
            return done(.tablePlace) { $0.places = places }
        }
        return nil
    }

    // MARK: Answering

    func numbersAnswer(_ words: Words, _ asked: Answer.Context) -> Answer {
        var context = asked
        func make(_ words: String, standings: [Standing] = [], leaders: [Leader] = [], next: [String]) -> Answer {
            Answer(words: words, standings: standings, leaders: leaders, context: context, suggestions: next)
        }
        if let name = context.unlisted {
            return make("\(name) isn't among the leading players this app has numbers for.", next: ["Who's the top scorer?", "Who has the most assists?"])
        }
        if context.topic == .playerTotal { return playerTotals(words, context) }

        // Each team is looked up in its own league, unless the question names one.
        let lines = context.teams.compactMap { team in (context.league ?? mainLeague(of: team.id)).flatMap { standing(of: team.id, in: $0) } }
        let leagues = Set(context.teams.compactMap { context.league ?? mainLeague(of: $0.id) })
        let league = leagues.first ?? askedLeague(context)
        if let missing = context.teams.first(where: { team in !lines.contains { $0.id == team.id } }) {
            return make("\(missing.shortName) aren't in \(context.league?.spokenName ?? "one of the app's tables").", next: [])
        }
        guard let table = tables[league], !table.isEmpty else { return make("The table isn't available right now.", next: []) }
        context.league = context.teams.isEmpty ? league : context.league

        switch context.topic {
        case .comparison:
            let isLeader = lines.first?.rank == 1
            var pair = lines.isEmpty ? Array(table.prefix(2)) : lines
            if pair.count == 1, case .top(let count)? = context.places, table.count > count {
                // The last place inside it, or the first outside for a team already there.
                pair.append(pair[0].rank > count ? table[count - 1] : table[count])
            }
            if pair.count == 1 { pair.append(isLeader ? table[min(1, table.count - 1)] : table[0]) }
            if leagues.count > 1 {
                let said = context.teams.map { "\($0.shortName) are in \(mainLeague(of: $0.id)?.spokenName ?? "another league")" }.formatted(.list(type: .and))
                return make("\(said), so they can't be compared.", next: [])
            }
            return make(comparison(pair, words, context), standings: pair.sorted { $0.rank < $1.rank }, next: ["Who's top of the table?", "Who's in the relegation zone?"])

        case .teamTotal:
            guard let figure = context.figure else { break }
            if let isHome = context.isHome, [.won, .drawn, .lost].contains(figure), let line = lines.first {
                guard let season = season(of: line.id, in: league), !season.points.isEmpty else { return make("\(line.team.shortName)'s home and away results aren't available right now.", next: []) }
                let record = season.record(atHome: isHome), value = figure == .won ? record.won : figure == .drawn ? record.drawn : record.lost
                return make("\(line.team.shortName) have \(figure.label ?? "") \(value == 0 ? "none" : "\(value)") of their \(record.played) league matches \(isHome ? "at home" : "away").", standings: [line], next: ["Where are they in the table?", "Who do they play next?"])
            }
            let sorted = lines.sorted { figure.value($0, teams: table.count) > figure.value($1, teams: table.count) }
            var said = sorted.map { "\($0.team.shortName) \(figure.sentence(figure.value($0, teams: table.count), played: $0.played))" }.formatted(.list(type: .and)) + "."
            if context.isCombined, lines.count > 1 {
                let values = lines.map { figure.value($0, teams: table.count) }, noun = figure.label ?? "points"
                said = zip(lines, values).map { "\($0.team.shortName) have \($1)" }.formatted(.list(type: .and)) + ". That's \(values.reduce(0, +)) \(noun) between them."
            } else if figure == .points, let line = lines.first { said = "\(line.team.shortName) have \(Standing.points(line.points)) from \(line.played) matches, and are \(line.rank.ordinal) in \(league.spokenName)." }
            return make(said, standings: sorted, next: lines.count == 1 ? ["Where are they in the table?", "Are they in good form?", "Who do they play next?"] : ["Who's top of the table?"])

        case .bestTeam:
            guard let figure = context.figure else { break }
            let high = context.wantsHighest
            let sorted = table.sorted { let a = figure.value($0, teams: table.count), b = figure.value($1, teams: table.count); return a == b ? $0.rank < $1.rank : high ? a > b : a < b }
            let best = figure.value(sorted[0], teams: table.count), level = sorted.prefix { figure.value($0, teams: table.count) == best }
            let names = level.count > 4 ? "\(level.count) teams" : level.map(\.team.shortName).formatted(.list(type: .and))
            let word = switch figure {
            case .scored: "have scored the \(high ? "most" : "fewest") goals"
            case .conceded: "have conceded the \(high ? "most" : "fewest") goals"
            case .points: "have the \(high ? "most" : "fewest") points"
            case .difference: "have the \(high ? "best" : "worst") goal difference"
            default: "have \(figure.label ?? "") the \(high ? "most" : "fewest") matches"
            }
            return make("\(names) \(word) in \(league.spokenName), with \(figure.text(best))\(level.count > 1 ? " each" : "").", standings: Array(sorted.prefix(5)), next: ["Who's top of the table?", "Who's the top scorer?"])

        case .tablePlace:
            let next = ["Who's top of the table?", "Who's in the relegation zone?", "Who's the top scorer?"]
            switch context.places {
            case .rank(let rank):
                guard let line = table.first(where: { $0.rank == rank }) else { return make("\(league.spokenName.prefix(1).uppercased() + league.spokenName.dropFirst()) only has \(table.count) teams.", next: next) }
                context.teams = [line.team]
                if rank == 1 { return make(answer(.leader(league)).words, standings: line.neighbours(in: table), next: next) }
                return make("\(line.team.shortName) are \(rank.ordinal) in \(league.spokenName), with \(Standing.points(line.points)).", standings: line.neighbours(in: table), next: ["Are they in good form?", "Who do they play next?", "How many points off the top are they?"])
            case .bottom:
                let line = table[table.count - 1]
                return make("\(line.team.shortName) are bottom of \(league.spokenName) with \(Standing.points(line.points)).", standings: Array(table.suffix(5)), next: next)
            case .top(let count):
                let top = Array(table.prefix(count))
                return make("The top \(top.count) in \(league.spokenName) are \(top.map(\.team.shortName).formatted(.list(type: .and))).", standings: top, next: next)
            case .relegation:
                guard let safe = league.lastSafeRank, table.count > safe else { return make("Nobody goes down from \(league.spokenName).", next: next) }
                let down = Array(table[safe...]), gap = table[safe - 1].points - table[safe].points
                return make("\(down.map(\.team.shortName).formatted(.list(type: .and))) are in the relegation places. \(table[safe - 1].team.shortName) are \(gap > 0 ? "\(Standing.points(gap)) above them" : "above them, but level on points").", standings: down, next: next)
            case nil: break
            }
        default: break
        }
        return unsure(context.teams)
    }

    private func comparison(_ lines: [Standing], _ words: Words, _ context: Answer.Context) -> String {
        if lines.count > 2 { return lines.sorted { $0.rank < $1.rank }.map { "\($0.team.shortName) are \($0.rank.ordinal) with \(Standing.points($0.points))." }.joined(separator: " ") }
        let first = lines[0], second = lines[1], upper = first.rank < second.rank ? first : second, lower = first.rank < second.rank ? second : first
        let gap = upper.points - lower.points
        if let figure = context.figure, figure != .left {
            let table = tables[mainLeague(of: first.id) ?? .premierLeague]?.count ?? 20
            return lines.sorted { figure.value($0, teams: table) > figure.value($1, teams: table) }.map { "\($0.team.shortName) \(figure.sentence(figure.value($0, teams: table), played: $0.played))" }.formatted(.list(type: .and)) + "."
        }
        let facts = "\(upper.team.shortName) are \(upper.rank.ordinal) with \(upper.points), and \(lower.team.shortName) are \(lower.rank.ordinal) with \(lower.points)."

        // "Is Chelsea above Everton?" wants a yes or a no.
        var verdict = ""
        if words.starts(with: "is", "are"), context.teams.count == 2, words.has("above", "higher", "ahead", "better", "below", "lower", "behind", "worse") {
            let asksAbove = words.has("above", "higher", "ahead", "better")
            verdict = (first.rank < second.rank) == asksAbove ? "Yes. " : "No. "
        }
        if gap == 0 {
            let isSplit = upper.goalDifference != lower.goalDifference && mainLeague(of: upper.id) != .laLiga
            return "\(verdict)\(upper.team.shortName) and \(lower.team.shortName) are level on \(Standing.points(upper.points)). \(upper.team.shortName) are \(upper.rank.ordinal) and \(lower.team.shortName) \(lower.rank.ordinal)\(isSplit ? " on goal difference" : "")."
        }
        if words.has("catch", "overtake", "pass"), context.teams.count == 1 || first.id == lower.id {
            if context.when != .anyTime, gap > 3 { return "Not from one match. A win is worth 3 points, and \(lower.team.shortName) are \(Standing.points(gap)) behind \(upper.team.shortName)." }
            return "\(lower.team.shortName) need \(Standing.points(gap)) to draw level with \(upper.team.shortName), if \(upper.team.shortName) don't add to their \(upper.points). That's \(gap <= 3 ? "one win" : "at least \((gap + 2) / 3) wins")."
        }
        let lead = "\(upper.team.shortName) are \(Standing.points(gap)) ahead of \(lower.team.shortName)."
        return "\(verdict)\(lead) \(facts)"
    }

    private func playerTotals(_ words: Words, _ context: Answer.Context) -> Answer {
        let wantsAssists = words.has("assists", "assist", "assisted"), wantsGoals = !wantsAssists || words.has("goals", "goal", "scored")
        func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }
        var rows: [Leader] = [], said: [String] = []
        for player in context.players {
            guard let league = League.allCases.first(where: { league in (leaders[league].map { $0.scorers + $0.assists } ?? []).contains { $0.id == player.id } }), let lists = leaders[league] else { continue }
            var parts: [String] = []
            for (isWanted, list, noun) in [(wantsGoals, lists.scorers, "goal"), (wantsAssists, lists.assists, "assist")] where isWanted {
                if let entry = list.first(where: { $0.id == player.id }) {
                    parts.append(count(entry.value, noun))
                    rows.append(entry)
                } else {
                    // The feed lists only the leading players.
                    parts.append(list.last.map { "fewer than \(count($0.value + 1, noun))" } ?? "no \(noun)s listed")
                }
            }
            let isBest = !(wantsGoals && wantsAssists) && context.players.count == 1 && (wantsGoals ? lists.scorers : lists.assists).first?.id == player.id
            // The league is said once for two players from the same one.
            let isSame = context.players.count == 2 && player == context.players[0] && rows.count == 1 && (lists.scorers + lists.assists).contains { $0.id == context.players[1].id }
            said.append("\(player.name) has \(parts.joined(separator: " and "))\(isSame ? "" : " in \(league.spokenName)")\(isBest ? ", more than anyone else" : "")")
        }
        guard !said.isEmpty else { return unsure([]) }
        var text = said.formatted(.list(type: .and)) + "."
        if context.players.count == 2, rows.count == 2, wantsGoals != wantsAssists, words.has("more", "most", "than", "better", "or") {
            let gap = abs(rows[0].value - rows[1].value)
            if words.starts(with: "has", "does") { text = (rows[0].value > rows[1].value ? "Yes. " : "No. ") + text }
            text += gap == 0 ? " They're level." : " That's \(gap) more for \((rows[0].value > rows[1].value ? rows[0] : rows[1]).name)."
            rows.sort { $0.value > $1.value }
        }
        // "Who do they play next?" then means the player's club.
        var context = context
        if context.players.count == 1, let club = context.players[0].teamID, let league = mainLeague(of: club), let line = standing(of: club, in: league) { context.teams = [line.team] }
        return Answer(words: text, leaders: rows, context: context, suggestions: ["Who's the top scorer?", "Who has the most assists?"])
    }

    /// Says so when a question isn't understood, and offers ones like it that would be.
    func unsure(_ teams: [Team], _ words: String = "I'm not sure what you're asking.") -> Answer {
        let ideas = if teams.count > 1 {
            ["How many points apart are \(teams[0].shortName) and \(teams[1].shortName)?", "Who is higher, \(teams[0].shortName) or \(teams[1].shortName)?"]
        } else if let team = teams.first {
            ["Where are \(team.shortName) in the table?", "How did \(team.shortName) get on?", "Who do \(team.shortName) play next?"]
        } else {
            ["Who's top of the table?", "Who's the top scorer?", "What's on this weekend?"]
        }
        return Answer(words: "\(words) You could try one of these:", suggestions: ideas)
    }
}
