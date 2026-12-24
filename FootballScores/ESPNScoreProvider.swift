import Foundation

/// Reads ESPN's public scoreboard feed. The feed is unofficial and undocumented,
/// so everything specific to it stays in this file.
struct ESPNScoreProvider: ScoreProvider {
    enum FeedError: Error { case badResponse }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    func matches(in league: League, on day: Date) async throws -> [Match] {
        let calendar = Calendar.current
        var found: [String: Match] = [:]
        for key in Self.feedDays(covering: day, calendar: calendar) {
            for match in try await fetch(league, dates: key) {
                found[match.id] = match
            }
        }
        return found.values
            .filter { calendar.isDate($0.kickoff, inSameDayAs: day) }
            .sorted { ($0.kickoff, $0.home.name) < ($1.kickoff, $1.home.name) }
    }

    func matches(in league: League, monthOf date: Date) async throws -> [Match] {
        try await fetch(league, dates: Self.key(for: date, format: "yyyyMM"))
    }

    func table(of league: League) async throws -> [Standing] {
        try Self.decodeTable(await load("v2/sports/soccer/\(league.rawValue)/standings"))
    }

    func leaders(of league: League) async throws -> Leaders {
        try Self.decodeLeaders(await load("site/v2/sports/soccer/\(league.rawValue)/statistics"))
    }

    func squad(of team: Team, in league: League) async throws -> [Player] {
        struct Feed: Decodable {
            struct Athlete: Decodable { let id: String?; let displayName: String? }
            let athletes: [Athlete]?
        }
        let feed = try JSONDecoder().decode(Feed.self, from: await load("site/v2/sports/soccer/\(league.rawValue)/teams/\(team.id)/roster"))
        return (feed.athletes ?? []).compactMap { player in
            guard let id = player.id, let name = player.displayName else { return nil }
            return Player(id: id, name: name, team: team)
        }
    }

    func detail(of match: Match) async throws -> MatchDetail {
        let data = try await load("site/v2/sports/soccer/\(match.league.rawValue)/summary",
                                  query: [URLQueryItem(name: "event", value: match.id)])
        return try Self.decodeDetail(data, homeID: match.home.id, awayID: match.away.id)
    }

    static func decodeLeaders(_ data: Data) throws -> Leaders {
        struct Feed: Decodable {
            struct Category: Decodable { let name: String?; let leaders: [Entry]? }
            struct Entry: Decodable { let value: Double?; let athlete: Athlete? }
            struct Athlete: Decodable { let id: String?; let displayName: String?; let team: Club? }
            struct Club: Decodable { let id: String?; let displayName: String? }
            let stats: [Category]
        }
        let stats = try JSONDecoder().decode(Feed.self, from: data).stats
        func list(_ name: String) -> [Leader] {
            (stats.first { $0.name == name }?.leaders ?? []).compactMap { entry in
                guard let player = entry.athlete, let id = player.id, let name = player.displayName,
                      let value = entry.value else { return nil }
                return Leader(id: id, name: name, teamID: player.team?.id, teamName: player.team?.displayName ?? "",
                              value: Int(value))
            }
        }
        return Leaders(scorers: list("goalsLeaders"), assists: list("assistsLeaders"))
    }

    static func decodeDetail(_ data: Data, homeID: Team.ID, awayID: Team.ID) throws -> MatchDetail {
        struct Feed: Decodable {
            struct Box: Decodable { let teams: [Side]? }
            struct Side: Decodable { let team: TeamRef; let statistics: [Stat]? }
            struct TeamRef: Decodable { let id: String }
            struct Stat: Decodable { let name: String?; let displayValue: String? }
            struct Info: Decodable { let venue: Venue?; let attendance: Int? }
            struct Venue: Decodable { let address: Address? }
            struct Address: Decodable { let city: String? }
            let boxscore: Box?
            let gameInfo: Info?
        }
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        func value(_ name: String, for teamID: Team.ID) -> Double? {
            feed.boxscore?.teams?.first { $0.team.id == teamID }?.statistics?
                .first { $0.name == name }?.displayValue.flatMap(Double.init)
        }
        let shown = [("Possession", "possessionPct"), ("Shots", "totalShots"), ("On target", "shotsOnTarget"),
                     ("Passes", "totalPasses"), ("Corners", "wonCorners"), ("Fouls", "foulsCommitted"),
                     ("Yellow cards", "yellowCards"), ("Red cards", "redCards")]
        return MatchDetail(
            stats: shown.compactMap { label, name in
                guard let home = value(name, for: homeID), let away = value(name, for: awayID) else { return nil }
                return .init(label: label, home: home, away: away, isPercent: name == "possessionPct")
            },
            city: feed.gameInfo?.venue?.address?.city, attendance: feed.gameInfo?.attendance)
    }

    static func decodeTable(_ data: Data) throws -> [Standing] {
        struct Feed: Decodable {
            struct Group: Decodable { let standings: Table }
            struct Table: Decodable { let entries: [Entry] }
            struct Entry: Decodable { let team: FeedTeam; let stats: [Stat] }
            struct FeedTeam: Decodable {
                let id: String
                let displayName: String
                let shortDisplayName: String?
                let abbreviation: String?
                let logos: [Logo]?
            }
            struct Logo: Decodable { let href: String }
            struct Stat: Decodable { let name: String?; let value: Double? }
            let children: [Group]
        }
        guard let entries = try JSONDecoder().decode(Feed.self, from: data).children.first?.standings.entries else {
            throw FeedError.badResponse
        }
        return entries.compactMap { entry -> Standing? in
            func stat(_ name: String) -> Int? { entry.stats.first { $0.name == name }?.value.map { Int($0) } }
            guard let rank = stat("rank"), let points = stat("points") else { return nil }
            let team = entry.team
            return Standing(
                team: Team(id: team.id, name: team.displayName, shortName: team.shortDisplayName ?? team.displayName,
                           abbreviation: team.abbreviation ?? "", logo: team.logos?.first.flatMap { URL(string: $0.href) }),
                rank: rank, played: stat("gamesPlayed") ?? 0,
                goalDifference: stat("pointDifferential") ?? 0, points: points,
                won: stat("wins") ?? 0, drawn: stat("ties") ?? 0, lost: stat("losses") ?? 0,
                goalsFor: stat("pointsFor") ?? 0
            )
        }
        .sorted { $0.rank < $1.rank }
    }

    // MARK: Feed dates

    /// The feed groups matches by US Eastern day, not by the user's day.
    private static let feedCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// The feed days that overlap one local day: usually two.
    static func feedDays(covering day: Date, calendar: Calendar) -> [String] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        let first = key(for: interval.start, format: "yyyyMMdd")
        let last = key(for: interval.end.addingTimeInterval(-1), format: "yyyyMMdd")
        return first == last ? [first] : [first, last]
    }

    private static func key(for date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = feedCalendar
        formatter.timeZone = feedCalendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    // MARK: Loading

    private func fetch(_ league: League, dates: String) async throws -> [Match] {
        let data = try await load("site/v2/sports/soccer/\(league.rawValue)/scoreboard", query: [
            URLQueryItem(name: "dates", value: dates),
            URLQueryItem(name: "limit", value: "400"),
        ])
        return try Self.decode(data, league: league)
    }

    private func load(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        let url = URL(string: "https://site.api.espn.com/apis/\(path)")!.appending(queryItems: query)
        let (data, response) = try await Self.session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FeedError.badResponse }
        return data
    }

    static func decode(_ data: Data, league: League) throws -> [Match] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mmX"
        return try JSONDecoder().decode(Scoreboard.self, from: data).events.compactMap { event in
            guard let kickoff = formatter.date(from: event.date) else { return nil }
            return event.match(league: league, kickoff: kickoff)
        }
    }
}

// MARK: - Feed format

private struct Scoreboard: Decodable {
    let events: [Event]

    struct Event: Decodable {
        let id: String
        let date: String
        let status: Status
        let season: Season?
        let competitions: [Competition]

        /// The stage of a competition, such as "final". For a league it's the season's name.
        struct Season: Decodable { let slug: String? }
    }

    struct Status: Decodable {
        struct Kind: Decodable {
            let name: String
            let state: String
            let completed: Bool?
            let description: String?
            let shortDetail: String?
        }
        let displayClock: String?
        let type: Kind
    }

    struct Competition: Decodable {
        struct Venue: Decodable { let fullName: String? }
        let competitors: [Competitor]
        let details: [Detail]?
        let venue: Venue?
    }

    struct Competitor: Decodable {
        struct TeamInfo: Decodable {
            let id: String
            let displayName: String
            let shortDisplayName: String?
            let abbreviation: String?
            let logo: String?
        }
        let homeAway: String
        let score: String?
        let shootoutScore: Double?
        let team: TeamInfo
    }

    struct Detail: Decodable {
        struct Clock: Decodable { let displayValue: String? }
        struct TeamRef: Decodable { let id: String }
        struct Athlete: Decodable { let displayName: String? }
        let clock: Clock?
        let team: TeamRef?
        let scoringPlay: Bool?
        let redCard: Bool?
        let yellowCard: Bool?
        let penaltyKick: Bool?
        let ownGoal: Bool?
        let shootout: Bool?
        let athletesInvolved: [Athlete]?
    }
}

private extension Scoreboard.Event {
    func match(league: League, kickoff: Date) -> Match? {
        guard let game = competitions.first,
              let home = game.competitors.first(where: { $0.homeAway == "home" }),
              let away = game.competitors.first(where: { $0.homeAway == "away" })
        else { return nil }

        var shootout: String?
        if let h = home.shootoutScore, let a = away.shootoutScore, h + a > 0 {
            shootout = "\(Int(h))–\(Int(a)) on penalties"
        }

        return Match(
            id: id, league: league, kickoff: kickoff,
            home: home.team.model, away: away.team.model,
            homeScore: Int(home.score ?? "") ?? 0, awayScore: Int(away.score ?? "") ?? 0,
            shootout: shootout, phase: status.phase, venue: game.venue?.fullName,
            events: (game.details ?? []).enumerated().compactMap { $1.event(id: $0) },
            // The feed leaves out whether a ground is neutral, but the finals of these competitions always are.
            isNeutral: ["final", "promotion-final"].contains(season?.slug ?? "")
        )
    }
}

private extension Scoreboard.Status {
    var phase: Match.Phase {
        let interruptions = ["POSTPONED", "CANCELED", "CANCELLED", "ABANDONED", "SUSPENDED", "DELAYED"]
        if interruptions.contains(where: type.name.contains) {
            return .disrupted(label: type.description ?? "Off")
        }
        switch type.state {
        case "in":
            if type.name.contains("HALFTIME") { return .live(clock: "HT") }
            return .live(clock: displayClock ?? type.shortDetail ?? "Live")
        case "post":
            return .finished(label: type.shortDetail ?? "FT")
        default:
            return .scheduled
        }
    }
}

private extension Scoreboard.Competitor.TeamInfo {
    var model: Team {
        Team(id: id, name: displayName, shortName: shortDisplayName ?? displayName,
             abbreviation: abbreviation ?? String(displayName.prefix(3)).uppercased(),
             logo: logo.flatMap(URL.init(string:)))
    }
}

private extension Scoreboard.Detail {
    func event(id: Int) -> MatchEvent? {
        guard let team, shootout != true else { return nil }
        let kind: MatchEvent.Kind
        if scoringPlay == true {
            kind = ownGoal == true ? .ownGoal : penaltyKick == true ? .penalty : .goal
        } else if redCard == true {
            kind = .redCard
        } else if yellowCard == true {
            kind = .yellowCard
        } else {
            return nil
        }
        return MatchEvent(id: id, kind: kind, minute: clock?.displayValue ?? "",
                          player: athletesInvolved?.first?.displayName, teamID: team.id)
    }
}
