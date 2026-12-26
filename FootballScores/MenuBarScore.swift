import AppKit

/// Which matches the menu bar shows.
enum MenuBarChoice: String, CaseIterable, Identifiable {
    case all, yours, one

    var id: Self { self }

    var name: String {
        switch self {
        case .all: "Cycle through all matches"
        case .yours: "Cycle through your teams' matches"
        case .one: "Show one match"
        }
    }
}

/// A match in a few characters, such as "FUL 2–1 BHA 67'".
@MainActor
enum MenuBarScore {
    /// What to announce when someone scores.
    struct Goal: Equatable {
        var isPenalty = false
        /// Such as "Muniz 67'", or nil until the feed names the player.
        var scorer: String?

        init(_ event: MatchEvent?) {
            guard let event else { return }
            isPenalty = event.kind == .penalty
            guard let player = event.player else { return }
            // The surname, cut short if needed: macOS hides a menu bar item that doesn't fit.
            let parts = player.split(separator: " ")
            let surname = parts.dropFirst().joined(separator: " ")
            let name = surname.isEmpty ? player : surname
            let short = name.count > 14 ? name.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : name
            scorer = [short, event.kind == .ownGoal ? "(og)" : nil, event.minute].compactMap { $0 }.joined(separator: " ")
        }

        var word: String { isPenalty ? "PENALTY!" : "GOAL!" }
        var spoken: String { (isPenalty ? "Penalty scored! " : "Goal! ") }
    }

    static func text(_ match: Match, isHidden: Bool = false, goal: Goal? = nil, isLit: Bool = true) -> String {
        let score = isHidden ? "v" : "\(match.homeScore)–\(match.awayScore)"
        let teams = "\(match.home.abbreviation) \(score) \(match.away.abbreviation)"
        // In place of the minute, so there is less to read. A hidden result mustn't hint at a goal.
        guard let goal, !isHidden else { return "\(teams) \(match.statusText)" }
        // While it flashes, a gap of the same width keeps the teams still.
        let word = isLit ? goal.word : String(repeating: space, count: Int((width(goal.word) / width(space)).rounded()))
        return [word, teams, goal.scorer].compactMap { $0 }.joined(separator: " ")
    }

    /// Hair spaces either side make each match as wide as the widest, so that the menu bar's
    /// other icons stay still when the next one takes its turn.
    static func padded(_ match: Match, among all: [Match], goal: Goal? = nil, isLit: Bool = true, hides: (Match) -> Bool = { _ in false }) -> String {
        let text = text(match, isHidden: hides(match), goal: goal, isLit: isLit)
        let missing = (all.map { width(self.text($0, isHidden: hides($0))) }.max() ?? 0) - width(text)
        let count = max(0, Int((missing / width(space)).rounded()))
        return String(repeating: space, count: count / 2) + text + String(repeating: space, count: count - count / 2)
    }

    static let space = "\u{200A}"

    static func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width }
}

extension Match {
    /// The last goal by one of these teams, or nil while the feed's list of goals is behind the score.
    func latestGoal(for scorers: [Team.ID]) -> MatchEvent? {
        [(home.id, homeScore), (away.id, awayScore)]
            .filter { scorers.contains($0.0) }
            .compactMap { team, score in
                let goals = events.filter { $0.isGoal && $0.teamID == team }.sorted { $0.order < $1.order }
                return goals.count == score ? goals.last : nil
            }
            .max { $0.order < $1.order }
    }
}
