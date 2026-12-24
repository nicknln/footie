import Foundation

// "What team does Erling Haaland play for?" Answered from the squad lists, without the model.

/// Someone in a club's squad.
struct Player: Hashable, Sendable {
    let id: String
    let name: String
    let team: Team
}

extension Player {
    /// How far a typed or misheard name is from this player's, or nil if it's someone else.
    /// "Erling Harland" and "Harland" are both close to Erling Haaland.
    static func distance(from wanted: String, to name: String) -> Int? {
        let wanted = Words(wanted).phrase, name = Words(name).phrase
        if " \(name) ".contains(" \(wanted) ") { return 0 }
        guard let first = wanted.first else { return nil }
        let typed = wanted.split(separator: " ").map(String.init), parts = name.split(separator: " ").map(String.init)
        if typed.count == 1 {
            // Short surnames are too alike to guess at.
            guard wanted.count >= 5, let surname = parts.last, surname.first == first else { return nil }
            let edits = edits(wanted, surname)
            return edits <= (wanted.count >= 7 ? 2 : 1) ? edits : nil
        }
        guard parts.count > 1 else { return nil }
        let surname = typed.dropFirst().joined(separator: " "), real = parts.dropFirst().joined(separator: " ")
        // "Vinny" and "Ollie" are short for Vinícius and Oliver, if the surname is right.
        if surname == real, parts[0].hasPrefix(typed[0].prefix(2)) { return 1 }
        guard edits(typed[0], parts[0]) <= 1 else { return nil }
        let edits = edits(surname, real)
        return surname.first == real.first && edits <= max(1, real.count / 3) ? edits : nil
    }

    /// The letters to add, remove or change to turn one word into another.
    private static func edits(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let change = corner + (a[i] == b[j] ? 0 : 1)
                corner = row[j + 1]
                row[j + 1] = min(change, row[j] + 1, corner + 1)
            }
        }
        return row[b.count]
    }
}

extension ScoreStore {
    /// The player a question wants the club of, or nil if it isn't that kind of question.
    /// It's certain only when nothing but a player would make sense, as in "Who does Saka play for?"
    static func playerClubAsked(in words: Words) -> (name: String, isCertain: Bool)? {
        let ending = #"(?: currently| now| right now| these days| at the moment| at)? $"#
        let patterns: [(String, Bool)] = [
            (#"(?:what|which)(?: is)?(?: the)?(?: football)? (?:team|club|side) (?:does |do |is |has )?(.+?) (?:play|plays|playing) for"#, true),
            (#"^ (?:so |and )?who (?:does |do |is )?(.+?) (?:play|plays|playing) for"#, true),
            (#"^ (?:does|is) (.+?) (?:play|playing) for "#, true),
            (#"(?:what|which) (?:team|club|side) (?:does|is) (.+?) (?:play|playing|on|at|in|with)(?: on| in)?"# + ending, false),
            (#"^ where (?:does|is) (.+?) (?:play|playing)"# + ending, false),
            (#"^ (?:what|whats|who|which)(?: is| are)? (.+?) (?:team|club)"# + ending, false),
        ]
        for (pattern, isCertain) in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(in: words.text, range: NSRange(words.text.startIndex..., in: words.text)),
                  let range = Range(match.range(at: 1), in: words.text) else { continue }
            let name = String(words.text[range])
            guard name.split(separator: " ").count <= 4, !Words(name).has("the", "a", "my", "our", "we", "i", "you", "they", "it", "that", "this", "match", "game", "team", "best", "top", "going") else { return nil }
            return (name, isCertain)
        }
        return nil
    }

    /// Answers a question about a player's club, or nil if this isn't one.
    func clubAnswer(_ text: String, after earlier: Answer.Context?) async -> Answer? {
        let words = Words(text)
        var asked = Self.playerClubAsked(in: words)
        // "What about Saka?" asks the same thing again.
        if asked == nil, earlier?.player != nil, words.count <= 6,
           let start = [" and what about ", " what about ", " how about ", " and "].first(where: { words.text.hasPrefix($0) }) {
            asked = (words.text.dropFirst(start.count).trimmingCharacters(in: .whitespaces), false)
        }
        guard let asked, !asked.name.isEmpty else { return nil }
        // "What team do Fulham play?" is about a match.
        guard teams(namedIn: asked.name).isEmpty else { return nil }

        var found: [Player] = []
        if Words(asked.name).has("he", "him", "his", "she", "her") {
            guard let name = earlier?.player?.name ?? earlier?.players.first?.name else { return Answer(words: "Which player do you mean?") }
            found = await players(called: name)
        } else {
            found = await players(called: asked.name)
        }
        guard let player = found.first else {
            guard asked.isCertain else { return nil }
            let name = asked.name.capitalized
            return Answer(words: squads.isEmpty ? "The squad lists aren't available right now." : "I couldn't find \(name) in the squads of your four leagues.",
                          suggestions: ["Who's the top scorer?", "Who has the most assists?"])
        }
        if found.count > 1 {
            let clubs = found.prefix(4).map { "\($0.name) plays for \($0.team.shortName)" }.formatted(.list(type: .and))
            return Answer(words: "\(clubs).", context: Answer.Context(topic: .tablePosition, teams: [], player: player))
        }
        var verdict = ""
        if words.starts(with: "does", "is"), let named = teams(namedIn: text).first { verdict = named.id == player.team.id ? "Yes. " : "No. " }
        let line = mainLeague(of: player.team.id).flatMap { standing(of: player.team.id, in: $0) }
        return Answer(words: "\(verdict)\(player.name) plays for \(player.team.shortName).", standings: line.map { [$0] } ?? [],
                      context: Answer.Context(topic: .tablePosition, teams: [player.team], player: player),
                      suggestions: ["How many goals has \(player.name) scored?", "Who do they play next?", "Where are they in the table?"])
    }

    /// Everyone a name could mean. Looks through one league's squads at a time and stops when it finds someone.
    private func players(called name: String) async -> [Player] {
        for league in League.allCases {
            await loadSquads(of: league)
            let near = (squads[league] ?? []).compactMap { player in Player.distance(from: name, to: player.name).map { (player, $0) } }
            guard let best = near.map(\.1).min() else { continue }
            let closest = near.filter { $0.1 == best }.map(\.0).sorted { $0.name < $1.name }
            // A guess has to be the only one.
            if best == 0 || closest.count == 1 { return closest }
        }
        return []
    }

    /// Loads the squads of a league's clubs once, the first time a question needs them.
    private func loadSquads(of league: League) async {
        guard squads[league] == nil, let table = tables[league], !table.isEmpty else { return }
        // A club in the Champions League may already be loaded from its own league.
        let loaded = Set(squads.values.joined().map(\.team.id)), source = provider
        let missing = table.map(\.team).filter { !loaded.contains($0.id) }
        let new = await withTaskGroup(of: [Player]?.self) { group in
            for team in missing { group.addTask { try? await source.squad(of: team, in: league) } }
            var squads: [[Player]] = []
            for await squad in group { if let squad { squads.append(squad) } }
            return squads
        }
        // Nothing is kept if the feed can't be reached, so the next question tries again.
        if !new.isEmpty || missing.isEmpty { squads[league] = new.flatMap { $0 } }
    }
}
