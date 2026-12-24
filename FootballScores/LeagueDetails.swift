import Foundation

/// A player's place in a league's scoring or assists list.
struct Leader: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let teamID: Team.ID?
    let teamName: String
    let value: Int
}

/// A league's leading players, best first.
struct Leaders: Hashable, Sendable {
    let scorers: [Leader]
    let assists: [Leader]
}

/// Statistics and facts too detailed for the scoreboard.
struct MatchDetail: Hashable, Sendable {
    struct Stat: Hashable, Identifiable, Sendable {
        let label: String
        let home: Double
        let away: Double
        var isPercent = false

        var id: String { label }
        /// The home side's part of the total, or nil if neither side has any.
        var homeShare: Double? { home + away > 0 ? home / (home + away) : nil }
        func text(_ value: Double) -> String { "\(Int(value.rounded()))\(isPercent ? "%" : "")" }
    }

    let stats: [Stat]
    let city: String?
    let attendance: Int?
}

extension League {
    var region: String {
        switch self {
        case .premierLeague, .championship: "England"
        case .laLiga: "Spain"
        case .championsLeague: "Europe"
        }
    }

    /// The competition's logo, in the form `Crest` draws.
    var badge: Team {
        let number = switch self {
        case .premierLeague: 23
        case .championship: 24
        case .laLiga: 15
        case .championsLeague: 2
        }
        return Team(id: rawValue, name: name, shortName: name, abbreviation: "",
                    logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500/\(number).png"))
    }

    /// The season a date falls in, such as "2026/27". Seasons start in the summer.
    static func season(on date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        let start = (parts.year ?? 0) - ((parts.month ?? 1) < 7 ? 1 : 0)
        return "\(start)/" + String(format: "%02d", (start + 1) % 100)
    }
}
