import AppKit

/// Which live matches the menu bar shows.
enum MenuBarChoice: String, CaseIterable, Identifiable {
    case all, yours, one

    var id: Self { self }

    var name: String {
        switch self {
        case .all: "Cycle through all live matches"
        case .yours: "Cycle through your teams' matches"
        case .one: "Show one match"
        }
    }
}

/// A match in a few characters, such as "FUL 2–1 BHA 67'".
@MainActor
enum MenuBarScore {
    static func text(_ match: Match) -> String {
        "\(match.home.abbreviation) \(match.homeScore)–\(match.awayScore) \(match.away.abbreviation) \(match.statusText)"
    }

    /// Hair spaces either side make each match as wide as the widest, so that the menu bar's
    /// other icons stay still when the next one takes its turn.
    static func padded(_ match: Match, among all: [Match]) -> String {
        let text = text(match)
        let missing = (all.map { width(self.text($0)) }.max() ?? 0) - width(text)
        let count = max(0, Int((missing / width(space)).rounded()))
        return String(repeating: space, count: count / 2) + text + String(repeating: space, count: count - count / 2)
    }

    static let space = "\u{200A}"

    static func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width }
}
