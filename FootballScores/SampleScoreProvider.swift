import Foundation

/// Invented scores for trying the live layout when nothing is being played.
/// Launch with `-sample YES` to use it.
struct SampleScoreProvider: ScoreProvider {
    /// A goal goes in shortly after launch, to show how alerts look.
    private static let goalTime = Date.now.addingTimeInterval(20)

    func matches(in league: League, on day: Date) async throws -> [Match] {
        all.filter { $0.league == league && Calendar.current.isDate($0.kickoff, inSameDayAs: day) }
    }

    func matches(in league: League, monthOf date: Date) async throws -> [Match] {
        all.filter { $0.league == league && Calendar.current.isDate($0.kickoff, equalTo: date, toGranularity: .month) }
    }

    func table(of league: League) async throws -> [Standing] {
        guard league == .premierLeague else { return [] }
        let lines = [("364", "Liverpool", 14, 36), ("331", "Brighton", 9, 30), ("362", "Aston Villa", 5, 27), ("357", "Leeds", 4, 25),
                     ("306", "Hull", 0, 22), ("370", "Fulham", -1, 20), ("368", "Everton", -4, 18), ("366", "Sunderland", -9, 13)]
        return lines.enumerated().map { index, line in
            Standing(team: team(line.0, line.1), rank: index + 1, played: 16, goalDifference: line.2, points: line.3)
        }
    }

    func leaders(of league: League) async throws -> Leaders {
        guard league == .premierLeague else { return Leaders(scorers: [], assists: []) }
        let players = [("370", "Fulham", 9), ("364", "Liverpool", 8), ("331", "Brighton", 6)].map {
            Leader(id: $0.0, name: "Sample Player", teamID: $0.0, teamName: $0.1, value: $0.2)
        }
        return Leaders(scorers: players, assists: players.reversed())
    }

    func detail(of match: Match) async throws -> MatchDetail {
        MatchDetail(stats: [.init(label: "Possession", home: 58, away: 42, isPercent: true),
                            .init(label: "Shots", home: 11, away: 7), .init(label: "Red cards", home: 0, away: 0)],
                    city: "Sampletown", attendance: 21_000)
    }

    private var all: [Match] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(byAdding: DateComponents(day: day, hour: hour), to: start) ?? start
        }
        /// Minutes from now, kept within today.
        func near(_ minutes: Double) -> Date {
            min(max(Date.now.addingTimeInterval(minutes * 60), start), at(1, 0).addingTimeInterval(-60))
        }
        let scored = Date.now > Self.goalTime
        let fulham = team("370", "Fulham"), brighton = team("331", "Brighton"), villa = team("362", "Aston Villa")
        let leeds = team("357", "Leeds"), everton = team("368", "Everton")
        let hull = team("306", "Hull"), liverpool = team("364", "Liverpool")
        let bolton = team("358", "Bolton"), burnley = team("379", "Burnley")
        let ft = Match.Phase.finished(label: "FT")
        return [
            match(1, .premierLeague, at(-3, 15), everton, hull, 1, 0, ft, [(.goal, "33'", everton)]),
            match(2, .championship, at(-3, 15), burnley, bolton, 2, 1, ft,
                  [(.goal, "8'", burnley), (.redCard, "40'", bolton), (.goal, "52'", bolton), (.penalty, "71'", burnley)]),
            match(3, .premierLeague, near(-240), villa, leeds, 1, 1, ft,
                  [(.goal, "12'", villa), (.ownGoal, "81'", leeds)]),
            match(4, .premierLeague, near(-80), fulham, brighton, scored ? 3 : 2, 1, .live(clock: scored ? "71'" : "67'"),
                  [(.goal, "12'", fulham), (.penalty, "38'", brighton), (.yellowCard, "51'", brighton), (.goal, "60'", fulham)]
                      + (scored ? [(.goal, "71'", fulham)] : [])),
            match(5, .championship, near(-80), bolton, burnley, 0, 1, .live(clock: "HT"), [(.goal, "44'", burnley)]),
            match(6, .premierLeague, near(150), hull, liverpool),
            match(7, .premierLeague, at(2, 14), brighton, villa),
            match(8, .premierLeague, at(2, 17), liverpool, fulham),
        ]
    }

    private func team(_ id: String, _ name: String) -> Team {
        Team(id: id, name: name, shortName: name, abbreviation: String(name.prefix(3)).uppercased(),
             logo: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png"))
    }

    private func match(_ id: Int, _ league: League, _ kickoff: Date, _ home: Team, _ away: Team, _ h: Int = 0, _ a: Int = 0,
                       _ phase: Match.Phase = .scheduled, _ events: [(MatchEvent.Kind, String, Team)] = []) -> Match {
        Match(id: "sample\(id)", league: league, kickoff: kickoff, home: home, away: away, homeScore: h, awayScore: a,
              shootout: nil, phase: phase, venue: "Sample Stadium",
              events: events.enumerated().map {
                  MatchEvent(id: $0, kind: $1.0, minute: $1.1, player: "Sample Player", teamID: $1.2.id)
              })
    }
}
