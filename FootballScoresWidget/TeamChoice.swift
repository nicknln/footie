import AppIntents

/// The team a widget shows, chosen with Edit Widget. Widgets can't see which teams the app follows,
/// because sharing that needs an Apple developer signature.
struct TeamChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Team"
    static let defaultQuery = TeamQuery()

    /// The league's code and the team's ID.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    var league: League? { id.split(separator: "/").first.flatMap { League(rawValue: String($0)) } }
    var teamID: Team.ID { id.split(separator: "/").last.map(String.init) ?? "" }
}

struct TeamQuery: EntityStringQuery {
    func entities(for identifiers: [TeamChoice.ID]) async throws -> [TeamChoice] {
        let leagues = Set(identifiers.compactMap { TeamChoice(id: $0, name: "").league })
        return try await teams(in: leagues).filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [TeamChoice] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(text) }
    }

    func suggestedEntities() async throws -> [TeamChoice] {
        try await teams(in: [.premierLeague, .championship, .laLiga]).sorted { $0.name < $1.name }
    }

    private func teams(in leagues: Set<League>) async throws -> [TeamChoice] {
        try await withThrowingTaskGroup(of: [TeamChoice].self) { group in
            for league in leagues {
                group.addTask {
                    try await ESPNScoreProvider().table(of: league).map { TeamChoice(id: "\(league.rawValue)/\($0.id)", name: $0.team.name) }
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }
        }
    }
}

struct ChooseTeam: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Team"
    @Parameter(title: "Team") var team: TeamChoice?
}
