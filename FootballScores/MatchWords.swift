import Foundation

// What Apple's AI is told about a finished match. The app works out all of it, because the model can't count.

extension MatchEvent {
    var isGoal: Bool { [.goal, .penalty, .ownGoal].contains(kind) }
    /// 45'+2' sorts after 45' and before 46'.
    var order: Double {
        let parts = minute.split { !$0.isNumber }.compactMap { Double($0) }
        return (parts.first ?? 0) + (parts.count > 1 ? parts[1] / 100 : 0)
    }
}

@MainActor extension Match {
    private var goals: [MatchEvent] { events.filter(\.isGoal).sorted { $0.order < $1.order } }
    var winner: Team? { homeScore == awayScore ? nil : homeScore > awayScore ? home : away }

    /// "Aston Villa won 2–0 away at Chelsea."
    var resultSentence: String {
        guard let winner else { return "\(home.shortName) and \(away.shortName) drew \(homeScore)–\(awayScore)." }
        let score = "\(max(homeScore, awayScore))–\(min(homeScore, awayScore))"
        return winner == home ? "\(home.shortName) won \(score) at home to \(away.shortName)." : "\(away.shortName) won \(score) away at \(home.shortName)."
    }

    /// Who led at some point, and whether the lead was overturned.
    private var story: (cameBack: Team?, wasLevelledLate: Bool, lastGoal: MatchEvent?) {
        var difference = 0, trailed: Set<Team.ID> = []
        for goal in goals {
            difference += goal.teamID == home.id ? 1 : -1
            if difference > 0 { trailed.insert(away.id) } else if difference < 0 { trailed.insert(home.id) }
        }
        let cameBack = winner.flatMap { trailed.contains($0.id) ? $0 : nil }
        let last = goals.last
        return (cameBack, winner == nil && (last?.order ?? 0) >= 80, last)
    }

    /// "in the 9th and 37th minutes", or "in first-half stoppage time"
    private static func spokenMinutes(_ events: [MatchEvent]) -> String {
        events.map { event in
            let parts = event.minute.split { !$0.isNumber }.compactMap { Int($0) }
            guard let minute = parts.first else { return "during the match" }
            if parts.count > 1 { return minute <= 45 ? "in first-half stoppage time" : "in stoppage time" }
            return "in the \(minute.ordinal) minute"
        }.formatted(.list(type: .and))
    }

    /// What made the match, in order. The goals themselves are listed under the recap.
    private var beats: (sentences: [String], events: [MatchEvent]) {
        var sentences: [String] = [], used: [MatchEvent] = []
        let story = story, reds = events.filter { $0.kind == .redCard }.sorted { $0.order < $1.order }
        // If the feed is missing a goal, only the result is certain.
        let isComplete = self.goals.count { $0.teamID == home.id } == homeScore && self.goals.count { $0.teamID == away.id } == awayScore
        let goals = isComplete ? self.goals : []
        func name(_ event: MatchEvent) -> String { event.player ?? "a player" }
        func side(_ event: MatchEvent) -> String { team(of: event).shortName }
        if let first = goals.first, homeScore > 0, awayScore > 0 {
            used.append(first)
            sentences.append(first.kind == .ownGoal ? "\(side(first)) went ahead through an own goal by \(name(first))." : "\(name(first)) put \(side(first)) ahead \(Self.spokenMinutes([first])).")
        }
        if isComplete, let team = story.cameBack { sentences.append("\(team.shortName) came from behind to win.") }
        for player in Set(goals.filter { $0.kind != .ownGoal }.compactMap(\.player)).sorted() {
            let own = goals.filter { $0.player == player && $0.kind != .ownGoal }
            guard own.count > 1 else { continue }
            used.append(own[0])
            sentences.append("\(player) scored \(own.count == 2 ? "twice" : "\(own.count) times") for \(side(own[0])).")
        }
        for red in reds.prefix(2) {
            used.append(red)
            sentences.append("\(name(red)) of \(side(red)) was sent off \(Self.spokenMinutes([red])).")
        }
        if isComplete, let last = story.lastGoal, last.kind != .ownGoal, last.order >= 80 {
            if winner == nil { used.append(last); sentences.append("\(name(last)) equalised for \(side(last)) \(Self.spokenMinutes([last])).") }
            else if abs(homeScore - awayScore) == 1, last.teamID == winner?.id { used.append(last); sentences.append("\(name(last)) scored the winner \(Self.spokenMinutes([last])).") }
        }
        if sentences.isEmpty, let first = goals.first {
            used.append(first)
            sentences.append(first.kind == .ownGoal ? "It began with an own goal by \(name(first))." : "\(name(first)) opened the scoring \(Self.spokenMinutes([first])).")
        }
        return (sentences, used)
    }

    var recapBrief: Brief {
        let beats = beats
        if beats.sentences.isEmpty { return Brief(instructions: "", facts: "", plain: resultSentence) }
        let facts = ([resultSentence] + beats.sentences).joined(separator: " ")
        var owners: [Int: String] = [:]
        for event in beats.events {
            guard !event.minute.contains("+"), let minute = Int(event.minute.filter(\.isNumber)), let player = event.player?.split(separator: " ").last else { continue }
            owners[minute] = String(player)
        }
        // Words that make a claim are only allowed when the facts make it too.
        let claims = ["sent", "sending", "dismissed", "red", "penalty", "spot", "late", "behind", "comeback", "winner", "equalised", "equaliser", "twice", "ahead", "own", "hat"]
        let factWords = Set(facts.lowercased().split { !$0.isLetter }.map(String.init))
        return Brief(
            instructions: """
                Join these sentences about a football match into two or three that flow naturally, in British English. \
                Keep every name, score and minute. Change the wording only to join them up. Add nothing: no opinions, no reasons and no description of the play.
                """,
            facts: facts, plain: facts,
            banned: ["thrilling", "dominant", "dominated", "injury", "unfortunately", "visitors", "hosts", "stadium", "tense", "decisive", "despite", "chances", "pressure", "dramatic", "crucial"]
                + claims.filter { !factWords.contains($0) },
            required: Set(beats.events.compactMap { $0.player?.split(separator: " ").last.map(String.init) }).sorted(),
            joiningWords: ["a", "an", "the", "and", "but", "with", "while", "before", "as", "then", "to", "for", "in", "of", "by", "from", "who", "when", "he", "his", "they", "their", "was", "had", "also", "both", "it", "at", "on",
                           "scored", "scoring", "scorer", "goal", "goals", "net", "netted", "netting", "found", "finding", "struck", "putting", "give", "giving", "gave", "lead", "opened", "opening", "secured", "victory", "win", "winning", "beat", "against", "including", "having", "drew", "draw", "ended", "match", "crystal", "levelled"],
            isProse: true, maxSentences: 3, owners: owners, maxLength: 420)
    }

    enum Verdict: String { case must = "Must watch", worth = "Worth your time", highlights = "Highlights will do" }

    /// How good a watch it was, and why, without anything that gives the result away.
    func watchability(_ detail: MatchDetail?) -> (verdict: Verdict, reasons: [String]) {
        var score = 0, reasons: [String] = []
        let total = homeScore + awayScore, story = story
        if total >= 5 { score += 3; reasons.append("lots of goals") } else if total >= 3 { score += 2; reasons.append("plenty of goals") }
        if story.cameBack != nil || story.wasLevelledLate { score += 2; reasons.append("a twist in the story") }
        if (story.lastGoal?.order ?? 0) >= 80, abs(homeScore - awayScore) <= 1 { score += 2; reasons.append("drama near the end") }
        let shots = detail?.stats.first { $0.label == "Shots" }.map { $0.home + $0.away } ?? 0
        if shots >= 26 { score += 1; reasons.append("lots of chances") }
        if events.count(where: { !$0.isGoal }) >= 6 { score += 1; reasons.append("plenty of bookings") }
        if reasons.isEmpty { reasons.append("a quiet match with few big moments") }
        return (score >= 4 ? .must : score >= 1 ? .worth : .highlights, reasons)
    }

    func watchBrief(_ detail: MatchDetail?) -> Brief {
        let (verdict, reasons) = watchability(detail)
        return Brief(
            instructions: """
                You tell football fans whether a match they missed is worth watching, without spoilers. \
                Write one short, friendly sentence in British English that mentions every feature in plain words. \
                Use only the features given. You don't know the teams or the result, so never mention or guess them.
                """,
            facts: "Verdict: \(verdict.rawValue). Features: \(reasons.joined(separator: ", ")).",
            plain: "Expect \(reasons.formatted(.list(type: .and))).",
            banned: ["win", "won", "wins", "winner", "beat", "beats", "lost", "loss", "loser", "draw", "drew", "comeback", "equaliser", "victory", "defeat", "red", "nil", "lively", "affair"],
            isVaried: true, maxLength: 170)
    }
}
