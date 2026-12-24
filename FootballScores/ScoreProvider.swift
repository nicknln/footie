import Foundation

/// Where scores come from. Implement this to swap in a different data source.
protocol ScoreProvider: Sendable {
    /// Matches kicking off during the given day in the user's time zone.
    func matches(in league: League, on day: Date) async throws -> [Match]
    /// Every match in the calendar month containing a date.
    func matches(in league: League, monthOf date: Date) async throws -> [Match]
    /// The league table, best team first.
    func table(of league: League) async throws -> [Standing]
    /// The players with the most goals and assists.
    func leaders(of league: League) async throws -> Leaders
    /// The players at a club.
    func squad(of team: Team, in league: League) async throws -> [Player]
    /// Statistics for a match that has kicked off.
    func detail(of match: Match) async throws -> MatchDetail
}

extension ScoreProvider {
    func squad(of team: Team, in league: League) async throws -> [Player] { [] }
}
