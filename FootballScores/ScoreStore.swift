import AppKit
import Network
import Observation

@MainActor
@Observable
final class ScoreStore {
    struct Day: Identifiable, Equatable {
        let date: Date
        let matches: [Match]
        var id: Date { date }
    }

    /// Where the timeline should scroll. Each request is unique, so repeating one still scrolls.
    struct ScrollRequest: Equatable {
        let matchID: Match.ID?
        private let token = UUID()
        init(matchID: Match.ID?) { self.matchID = matchID }
    }

    enum Page: Hashable {
        case timeline, league(League)

        var name: String {
            switch self {
            case .timeline: "timeline"
            case .league(let league): league.name
            }
        }
    }

    /// The page chosen in the sidebar. An open team covers it.
    private(set) var page = Page.timeline
    private(set) var leaders: [League: Leaders] = [:]
    private(set) var details: [Match.ID: MatchDetail] = [:]
    var showsFollowingOnly = false {
        didSet { scrollRequest = nil } // Start the new list at "now".
    }
    private(set) var scrollRequest: ScrollRequest?
    /// In a window too small for both, whether This Week is showing instead of the matches.
    var showsWeek = false

    struct Asked: Equatable, Identifiable {
        let id = UUID()
        let question: String
        var answer: Answer?
    }
    /// The questions being answered over the timeline, oldest first.
    private(set) var conversation: [Asked] = []
    var asked: Asked? { conversation.last }
    /// Whether the conversation takes the timeline's place, in a window without room for both.
    var askCoversTimeline = false
    /// Whether Ask is open over the page.
    var isAsking = false { didSet { if !isAsking { voice.cancel() } } }
    @ObservationIgnored let voice = VoiceInput()

    /// Hides finished matches' scores until each one is asked for.
    var hidesScores: Bool {
        didSet {
            shownScores = []
            defaults.set(hidesScores, forKey: Self.hidesScoresKey)
        }
    }
    private var shownScores: Set<Match.ID> = []
    /// The team pages opened so far. The last one covers the current page.
    private(set) var teamPath: [Team] = []
    var openTeam: Team? { teamPath.last }
    var previousTeam: Team? { teamPath.dropLast().last }
    private(set) var tables: [League: [Standing]] = [:] {
        didSet {
            standings = tables.mapValues { Dictionary($0.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
            forgetSums()
        }
    }
    /// The same tables by team, because most views look up one team at a time.
    private var standings: [League: [Team.ID: Standing]] = [:]
    private(set) var followedTeams: Set<String>
    /// Whether one team is followed. Watched separately, so following a team redraws only what shows it.
    @Observable final class FollowMark {
        fileprivate(set) var isOn: Bool
        init(isOn: Bool) { self.isOn = isOn }
    }
    @ObservationIgnored private var marks: [Team.ID: FollowMark] = [:]
    /// The leagues in the timeline and sidebar. Matches of followed teams show whatever their league.
    private(set) var leagues: Set<League>
    private(set) var hasChosenLeagues: Bool
    /// Shows the welcome over the main window.
    var isWelcoming: Bool
    /// Shows what changed since the version last used.
    var isShowingNews = false
    private(set) var news: [Release] = []
    @ObservationIgnored let updates = UpdateChecker()
    /// Asks before clearing everything.
    var isConfirmingReset = false
    /// A match opened from elsewhere in the app, which the timeline shows even if its league is hidden.
    private var revealedMatch: Match.ID?
    private(set) var enabledAlerts: Set<AlertKind>
    /// Turns every notification off without forgetting which kinds were chosen.
    private(set) var allowsAlerts: Bool { didSet { defaults.set(allowsAlerts, forKey: Self.allowsAlertsKey) } }
    /// Matches whose notifications are turned off, with their kick-offs so old ones can be forgotten.
    private var mutedMatches: [Match.ID: Date]
    private(set) var lastUpdated: Date?
    private(set) var isLoading = true
    private(set) var today: Date
    let isSample: Bool

    private var matches: [Match.ID: Match] = [:] {
        didSet {
            sortMatches()
            forgetSums()
        }
    }
    /// The same matches in kick-off order, sorted once when scores change instead of whenever a view draws.
    private var matchesByTeam: [Team.ID: [Match]] = [:]
    private var matchesByLeague: [League: [Match]] = [:]
    private var failures: Set<League> = []
    /// Squad lists, loaded only when Ask needs to know where someone plays.
    @ObservationIgnored var squads: [League: [Player]] = [:]
    @ObservationIgnored private var finalDetails: Set<Match.ID> = []
    /// Matches the user has opened or closed, overriding the default.
    private var openOverrides: [Match.ID: Bool] = [:]
    private var earlierDays = 7

    @ObservationIgnored private var tracker = AlertTracker()
    /// Called for each alert about a followed team.
    @ObservationIgnored var onAlert: ((MatchAlert) -> Void)?
    /// The day each competition's surrounding months were last loaded.
    @ObservationIgnored private var monthsLoaded: [League: Date] = [:]
    /// The season's results from before the timeline's months. Kept apart so the timeline stays short.
    private var seasonMatches: [League: [Match]] = [:] { didSet { forgetSums() } }
    /// Seasons and weeks already worked out, kept until a score or table changes.
    @ObservationIgnored private var seasons: [League: [Team.ID: Season?]] = [:]
    @ObservationIgnored private var weeks: [League: Week?] = [:]
    @ObservationIgnored private var seasonLoaded: [League: Date] = [:]
    private struct TableLoad {
        let day: Date
        let finished: Int
        let at: Date
        /// The feed can take a while to count a match that has just finished, so its table is loaded again.
        let isSettled: Bool
    }
    @ObservationIgnored private var tableLoads: [League: TableLoad] = [:]
    /// When each table was last asked for, so one that keeps failing isn't tried on every check.
    @ObservationIgnored private var tableAttempts: [League: Date] = [:]
    @ObservationIgnored private var leadersLoaded: [League: Date] = [:]
    @ObservationIgnored let provider: any ScoreProvider
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// The wait between checks, which `checkSoon` cuts short.
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var failedChecks = 0
    @ObservationIgnored private var lastFullCheck = Date.distantPast
    @ObservationIgnored private var isWindowVisible = true
    @ObservationIgnored private var isOnline = true
    private let calendar = Calendar.current
    private static let followedKey = "followedTeams"
    private static let mutedKey = "mutedAlerts"
    private static let mutedMatchesKey = "mutedMatches"
    private static let leaguesKey = "leagues"
    private static let welcomedKey = "welcomed"
    private static let hidesScoresKey = "hidesScores"
    private static let menuBarChoiceKey = "menuBarChoice"
    private static let menuBarSecondsKey = "menuBarSeconds"
    /// What 1.8 saved: whether to cycle, or show one match.
    private static let cyclesMenuBarKey = "cyclesMenuBar"
    private static let allowsAlertsKey = "allowsAlerts"
    private static let seenVersionKey = "seenVersion"

    init(provider: any ScoreProvider, isSample: Bool = false, defaults: UserDefaults = .standard) {
        self.provider = provider
        self.isSample = isSample
        self.defaults = defaults
        today = Calendar.current.startOfDay(for: .now)
        followedTeams = Set(defaults.stringArray(forKey: Self.followedKey) ?? [])
        let chosen = Set((defaults.stringArray(forKey: Self.leaguesKey) ?? []).compactMap(League.init))
        hasChosenLeagues = !chosen.isEmpty
        leagues = chosen.isEmpty ? Set(League.allCases) : chosen
        // Anyone who followed teams before the welcome existed has no need of it. Saved at once, so
        // quitting halfway through still brings it back.
        if defaults.object(forKey: Self.welcomedKey) == nil {
            defaults.set(defaults.object(forKey: Self.followedKey) != nil, forKey: Self.welcomedKey)
        }
        isWelcoming = !isSample && !defaults.bool(forKey: Self.welcomedKey)
        hidesScores = defaults.bool(forKey: Self.hidesScoresKey)
        menuBarChoice = defaults.string(forKey: Self.menuBarChoiceKey).flatMap(MenuBarChoice.init)
            ?? (defaults.object(forKey: Self.cyclesMenuBarKey) as? Bool == false ? .one : .yours)
        let seconds = defaults.integer(forKey: Self.menuBarSecondsKey)
        menuBarSeconds = Self.menuBarTimes.contains(seconds) ? seconds : 10
        allowsAlerts = defaults.object(forKey: Self.allowsAlertsKey) as? Bool ?? true
        let muted = defaults.stringArray(forKey: Self.mutedKey) ?? []
        enabledAlerts = Set(AlertKind.allCases.filter { !muted.contains($0.rawValue) })
        mutedMatches = (defaults.dictionary(forKey: Self.mutedMatchesKey) as? [Match.ID: Date] ?? [:])
            .filter { $0.value > .now.addingTimeInterval(-3 * 86400) }
        if !isSample, !isWelcoming {
            news = Release.unread(since: defaults.string(forKey: Self.seenVersionKey))
            isShowingNews = !news.isEmpty
        }
    }

    // MARK: Timeline

    var hasMatches: Bool { !matches.isEmpty }

    /// Live matches in every view of the app, including any that began before midnight.
    var liveMatches: [Match] { sorted(matches.values.filter(\.isLive)) }
    /// Those in the user's leagues or involving their teams.
    var shownLiveMatches: [Match] { liveMatches.filter(isShown) }
    var todaysMatches: [Match] { sorted(matches.values.filter { calendar.isDate($0.kickoff, inSameDayAs: today) }) }

    /// The timeline split around "now".
    func timeline(followingOnly: Bool) -> Timeline {
        let visible = matches.values.filter { followingOnly ? $0.involves(followedTeams) : isShown($0) }
        let live = visible.filter(\.isLive)
        let days = Dictionary(grouping: visible.filter { !$0.isLive }) { calendar.startOfDay(for: $0.kickoff) }
            .map { Day(date: $0.key, matches: sorted($0.value)) }
            .sorted { $0.date < $1.date }
        let cutoff = calendar.date(byAdding: .day, value: -earlierDays, to: today) ?? today
        let past = days.filter { $0.date < today }
        let current = days.first { $0.date == today }?.matches ?? []
        let isDone: (Match) -> Bool = { if case .finished = $0.phase { true } else { false } }
        return Timeline(
            past: past.filter { $0.date >= cutoff }, hasEarlier: past.contains { $0.date < cutoff },
            finishedToday: current.filter(isDone), live: sorted(live),
            laterToday: current.filter { !isDone($0) }, future: days.filter { $0.date > today }
        )
    }

    /// Whether this is a followed team's next match, which the timeline shows with a preview.
    func hasPreview(_ match: Match) -> Bool {
        match.phase == .scheduled && [match.home, match.away].contains { isFollowing($0) && nextMatch(of: $0.id)?.id == match.id }
    }

    private func isShown(_ match: Match) -> Bool {
        leagues.contains(match.league) || isYours(match) || match.id == revealedMatch
    }

    struct Timeline {
        let past: [Day]
        let hasEarlier: Bool
        let finishedToday: [Match]
        let live: [Match]
        let laterToday: [Match]
        let future: [Day]

        var isEmpty: Bool {
            past.isEmpty && !hasEarlier && finishedToday.isEmpty && live.isEmpty && laterToday.isEmpty && future.isEmpty
        }
    }

    private func sortMatches() {
        let all = sorted(matches.values)
        matchesByLeague = Dictionary(grouping: all, by: \.league)
        matchesByTeam = all.reduce(into: [:]) { teams, match in
            teams[match.home.id, default: []].append(match)
            teams[match.away.id, default: []].append(match)
        }
    }

    private func sorted(_ matches: some Sequence<Match>) -> [Match] {
        matches.sorted { ($0.kickoff, $0.home.name) < ($1.kickoff, $1.home.name) }
    }

    var errorMessage: String? {
        guard !failures.isEmpty else { return nil }
        if failures.count == League.allCases.count { return "Couldn't update scores. Check your connection." }
        let names = League.allCases.filter(failures.contains).map(\.name)
        return "Couldn't update \(names.formatted(.list(type: .and)))."
    }

    // MARK: Menu bar

    /// The matches that take turns in the menu bar: live ones, then today's results.
    var menuBarMatches: [Match] {
        switch menuBarChoice {
        case .all, .yours: menuBarLive + menuBarResults
        case .one: (menuBarLive.first ?? menuBarResults.last).map { [$0] } ?? []
        }
    }
    private var menuBarLive: [Match] { liveMatches.filter(isInMenuBar) }
    var menuBarResults: [Match] { todaysMatches.filter { $0.isFinished && isInMenuBar($0) } }
    private func isInMenuBar(_ match: Match) -> Bool {
        menuBarChoice == .all ? isShown(match) : match.involves(followedTeams)
    }
    /// The match to show in the menu bar, if there is one.
    var menuBarMatch: Match? {
        let all = menuBarMatches
        return all.first { $0.id == menuBarTurn } ?? all.first
    }
    var menuBarChoice: MenuBarChoice {
        didSet {
            defaults.set(menuBarChoice.rawValue, forKey: Self.menuBarChoiceKey)
            keepMenuBarTurning()
            checkIfStale()
        }
    }
    private var menuBarTurn: Match.ID?
    @ObservationIgnored private var menuBarTurns: Task<Void, Never>?
    /// How long each match shows before the next one's turn.
    var menuBarSeconds: Int {
        didSet {
            defaults.set(menuBarSeconds, forKey: Self.menuBarSecondsKey)
            // Starts at once, instead of after the rest of what could be a long turn.
            menuBarTurns?.cancel()
            menuBarTurns = nil
            keepMenuBarTurning()
        }
    }
    static let menuBarTimes = [5, 10, 30, 60, 120, 300]
    private struct MenuBarNews {
        let match: Match.ID
        /// The teams that just scored. Empty at half time and full time.
        var scorers: [Team.ID] = []
    }
    /// The goal, half time or full time being shown now, ahead of the usual turns.
    private var menuBarNews: MenuBarNews?
    @ObservationIgnored private var menuBarQueue: [MenuBarNews] = []
    @ObservationIgnored private var halfTimesShown: Set<Match.ID> = []
    @ObservationIgnored var menuBarNewsSeconds = 20.0
    /// False for the moments when a flashing "GOAL!" is blank.
    private(set) var isGoalLit = true
    @ObservationIgnored private var flashing: Task<Void, Never>?
    @ObservationIgnored var flashesGoals = { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The goal being announced, if there is one. Its scorer can arrive a little later than the score.
    var menuBarGoal: MenuBarScore.Goal? {
        guard let news = menuBarNews, !news.scorers.isEmpty, let match = menuBarMatch, match.id == news.match else { return nil }
        return MenuBarScore.Goal(match.latestGoal(for: news.scorers))
    }

    func showNextInMenuBar() {
        let all = menuBarMatches
        guard let shown = menuBarMatch, let index = all.firstIndex(where: { $0.id == shown.id }) else { return }
        menuBarTurn = all[(index + 1) % all.count].id
    }

    /// Runs only while there are matches to take turns, so nothing wakes the Mac the rest of the time.
    private func keepMenuBarTurning() {
        guard menuBarNews == nil else { return }
        guard menuBarMatches.count > 1 else {
            menuBarTurns?.cancel()
            menuBarTurns = nil
            return
        }
        guard menuBarTurns == nil else { return }
        menuBarTurns = Task { [weak self] in
            while let seconds = self?.menuBarSeconds, (try? await Task.sleep(for: .seconds(seconds), tolerance: .seconds(1))) != nil {
                self?.showNextInMenuBar()
            }
        }
    }

    /// News of any match taking turns shows at once. Items that arrive together follow each other.
    private func showInMenuBar(_ news: MenuBarNews) {
        guard menuBarMatches.contains(where: { $0.id == news.match }) else { return }
        menuBarQueue.append(news)
        guard menuBarNews == nil else { return }
        menuBarTurns?.cancel()
        menuBarTurns = nil
        showNextNews()
        Task { [weak self] in
            var hasWaited = false
            while let seconds = self?.menuBarNewsSeconds, (try? await Task.sleep(for: .seconds(seconds))) != nil,
                  let self, self.menuBarNews != nil {
                // Without a name yet, one more turn lets the next check bring it.
                if !hasWaited, self.menuBarQueue.isEmpty, let goal = self.menuBarGoal, goal.scorer == nil {
                    hasWaited = true
                } else {
                    hasWaited = false
                    self.showNextNews()
                }
            }
        }
    }

    private func showNextNews() {
        // Its team may have been unfollowed while it waited.
        let all = Set(menuBarMatches.map(\.id))
        menuBarQueue.removeAll { !all.contains($0.match) }
        menuBarNews = menuBarQueue.isEmpty ? nil : menuBarQueue.removeFirst()
        if let menuBarNews { menuBarTurn = menuBarNews.match } else { keepMenuBarTurning() }
        flashGoal()
    }

    /// Blinks once a second, well below the rate that can cause seizures, then stays lit.
    private func flashGoal() {
        flashing?.cancel()
        isGoalLit = true
        guard menuBarNews?.scorers.isEmpty == false, flashesGoals() else { return }
        flashing = Task { [weak self] in
            for _ in 0..<6 {
                for isLit in [false, true] {
                    guard (try? await Task.sleep(for: .seconds(isLit ? 0.4 : 0.6))) != nil else { return }
                    self?.isGoalLit = isLit
                }
            }
        }
    }

    // MARK: Goals

    /// A goal just scored by a followed team, while it is being celebrated on screen.
    struct Celebration: Equatable {
        let match: Match.ID
        let team: Team
        let start: Date
    }
    private(set) var celebration: Celebration?
    static let celebrationTime: Duration = .seconds(2.4)

    private func celebrate(_ goal: MatchAlert) {
        let teams = [goal.match.home, goal.match.away]
        // With the window out of sight, the notification is enough.
        guard isWindowVisible, let team = teams.first(where: { goal.scorers.contains($0.id) && isFollowing($0) }) else { return }
        let new = Celebration(match: goal.match.id, team: team, start: .now)
        celebration = new
        Task {
            try? await Task.sleep(for: Self.celebrationTime)
            if celebration == new { celebration = nil }
        }
    }

    // MARK: Opened match

    /// A match opened into a large card over the timeline.
    struct Expansion: Equatable {
        /// As it was when opened. An answer can show one from earlier in the season, which isn't among the loaded matches.
        let match: Match
        /// Where its row was, which the card grows from. Nil when it was opened from elsewhere.
        let origin: CGRect?
    }
    private(set) var expansion: Expansion?

    func expand(_ match: Match, from origin: CGRect?) { expansion = Expansion(match: match, origin: origin) }
    func closeExpansion() { expansion = nil }
    func match(_ id: Match.ID) -> Match? { matches[id] }

    // MARK: Teams

    /// A team's matches in the loaded months, earliest first.
    private func matches(of teamID: Team.ID) -> [Match] { matchesByTeam[teamID] ?? [] }

    func results(of teamID: Team.ID) -> [Match] { matches(of: teamID).filter(\.isFinished) }

    func fixtures(of teamID: Team.ID) -> [Match] {
        // A kick-off can be delayed, but one long past was never updated by the feed.
        let cutoff = Date.now.addingTimeInterval(-3 * 3600)
        return matches(of: teamID).filter { $0.phase == .scheduled && $0.kickoff > cutoff }
    }

    func nextMatch(of teamID: Team.ID) -> Match? { fixtures(of: teamID).first }

    func liveMatch(of teamID: Team.ID) -> Match? { matches(of: teamID).first(where: \.isLive) }

    func standing(of teamID: Team.ID, in league: League) -> Standing? {
        standings[league]?[teamID]
    }

    /// A team's own league, or the Champions League for clubs from leagues the app doesn't cover.
    func mainLeague(of teamID: Team.ID) -> League? {
        League.allCases.first { standing(of: teamID, in: $0) != nil }
    }

    /// The higher place a win could bring if nobody else's points change, or nil if it wouldn't help.
    func rankAfterWin(of teamID: Team.ID, in league: League) -> Int? {
        // Knockout rounds don't count towards the Champions League table.
        guard league != .championsLeague, let table = tables[league],
              let team = standing(of: teamID, in: league) else { return nil }
        let target = (team.points + 3, team.goalDifference + 1)
        let rank = 1 + table.count { $0.id != teamID && ($0.points, $0.goalDifference) > target }
        return rank < team.rank ? rank : nil
    }

    /// Every loaded match in one competition, earliest first.
    func matches(in league: League) -> [Match] { matchesByLeague[league] ?? [] }

    /// The followed teams that appear in a table or a loaded match, by name.
    var followedTeamList: [Team] {
        followedTeams.compactMap { id in
            if let league = mainLeague(of: id) { return standing(of: id, in: league)?.team }
            return matches(of: id).first.map { $0.home.id == id ? $0.home : $0.away }
        }
        .sorted { $0.shortName < $1.shortName }
    }

    func show(_ page: Page) {
        isAsking = false
        teamPath = []
        // Beside the timeline, it can stay while the timeline moves.
        expansion = nil
        showsWeek = false
        self.page = page
    }

    func showWeek() {
        show(.timeline)
        showsWeek = true
    }

    /// Opens a team straight from the sidebar, so going back returns to the current page.
    func showOnly(_ team: Team) {
        isAsking = false
        teamPath = [team]
    }

    func open(_ team: Team) { if team.id != openTeam?.id { teamPath.append(team) } }

    /// Goes back to the previous team's page, or to the page underneath.
    func closeTeam() {
        isAsking = false
        _ = teamPath.popLast()
    }

    // MARK: Hidden scores and questions

    func hides(_ match: Match) -> Bool { match.isFinished && hidesScores && !shownScores.contains(match.id) }
    func showScore(of match: Match) { shownScores.insert(match.id) }

    func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, asked?.answer != nil || asked?.question != question else { return }
        let earlier = Array(conversation.suffix(9)), new = Asked(question: question)
        isAsking = true
        // Typing or clicking a question replaces one being spoken.
        voice.cancel()
        conversation = earlier + [new]
        Task {
            // Straight after opening, the scores may still be on their way.
            for _ in 0..<40 where !hasMatches { try? await Task.sleep(for: .milliseconds(250)) }
            let here = openTeam.map { Answer.Context(teams: [$0], league: mainLeague(of: $0.id)) }
            let answer = hasMatches ? await answer(question, after: earlier.last { $0.answer?.context != nil }?.answer?.context ?? here)
                : Answer(words: "The scores haven't loaded yet. Check your connection, then ask again.")
            if let index = conversation.firstIndex(where: { $0.id == new.id }) { conversation[index].answer = answer }
        }
    }

    func closeAnswer() { conversation = [] }
    func startAsking() { isAsking.toggle() }

    func askByVoice() {
        guard !voice.isOn else { return voice.finish() }
        isAsking = true
        voice.start { [weak self] heard in
            guard let self else { return }
            ask(SpokenNames.corrected(heard, teams: tables.values.flatMap { $0.map(\.team) }))
        }
    }

    /// Opens a match's card over the timeline from Ask, which stays open beside it.
    func showTimelineKeepingCard() {
        let opened = expansion
        teamPath = []
        showsWeek = false
        page = .timeline
        expansion = opened
    }

    // MARK: Actions

    func isFollowing(_ team: Team) -> Bool { mark(team.id).isOn }

    /// Whether a followed team is playing in this match.
    func isYours(_ match: Match) -> Bool { isFollowing(match.home) || isFollowing(match.away) }

    private func mark(_ id: Team.ID) -> FollowMark {
        if let mark = marks[id] { return mark }
        // Read without being watched, or a view asking first would redraw for every team.
        let mark = FollowMark(isOn: _followedTeams.contains(id))
        marks[id] = mark
        return mark
    }

    func toggleFollow(_ team: Team) {
        followedTeams.formSymmetricDifference([team.id])
        mark(team.id).isOn = followedTeams.contains(team.id)
        defaults.set(followedTeams.sorted(), forKey: Self.followedKey)
        keepMenuBarTurning()
    }

    /// Choosing none shows them all.
    func setLeagues(_ chosen: Set<League>) {
        leagues = chosen.isEmpty ? Set(League.allCases) : chosen
        hasChosenLeagues = true
        defaults.set(leagues.map(\.rawValue).sorted(), forKey: Self.leaguesKey)
        if case .league(let league) = page, !leagues.contains(league) { show(.timeline) }
    }

    func finishWelcome() {
        defaults.set(true, forKey: Self.welcomedKey)
        // The whole app is new to them, so there is nothing to announce.
        defaults.set(Release.current, forKey: Self.seenVersionKey)
        isWelcoming = false
        jumpToNow()
    }

    func showNews() {
        news = Release.all
        isShowingNews = true
    }

    func finishNews() {
        defaults.set(Release.current, forKey: Self.seenVersionKey)
        isShowingNews = false
    }

    /// Forgets every choice and starts again at the welcome. Scores already loaded are kept.
    func reset() {
        for key in [Self.followedKey, Self.leaguesKey, Self.mutedKey, Self.mutedMatchesKey, Self.seenVersionKey] {
            defaults.removeObject(forKey: key)
        }
        defaults.set(false, forKey: Self.welcomedKey)
        followedTeams = []
        for mark in marks.values where mark.isOn { mark.isOn = false }
        leagues = Set(League.allCases)
        hasChosenLeagues = false
        enabledAlerts = Set(AlertKind.allCases)
        mutedMatches = [:]
        hidesScores = false
        menuBarChoice = .yours
        menuBarSeconds = 10
        allowsAlerts = true
        showsFollowingOnly = false
        openOverrides = [:]
        revealedMatch = nil
        earlierDays = 7
        conversation = []
        isShowingNews = false
        jumpToNow()
        isWelcoming = true
    }

    func sends(_ kind: AlertKind) -> Bool { allowsAlerts && enabledAlerts.contains(kind) }

    func setAllowsAlerts(_ isOn: Bool) {
        allowsAlerts = isOn
        // Turning them on with none chosen would do nothing.
        if isOn, enabledAlerts.isEmpty { AlertKind.allCases.forEach { setAlert($0, enabled: true) } }
    }

    func setAlert(_ kind: AlertKind, enabled: Bool) {
        if enabled {
            // Asking for one kind while all are off means just that one.
            if !allowsAlerts { enabledAlerts = [] }
            enabledAlerts.insert(kind)
            allowsAlerts = true
        } else {
            enabledAlerts.remove(kind)
        }
        let muted = Set(AlertKind.allCases).subtracting(enabledAlerts)
        defaults.set(muted.map(\.rawValue).sorted(), forKey: Self.mutedKey)
    }

    func isMuted(_ match: Match) -> Bool { mutedMatches[match.id] != nil }

    /// Turns one match's notifications off or on again. The match may not have loaded yet if macOS opened the app for this.
    func setMuted(_ id: Match.ID, _ muted: Bool) {
        mutedMatches[id] = muted ? max(match(id)?.kickoff ?? .now, .now) : nil
        defaults.set(mutedMatches, forKey: Self.mutedMatchesKey)
    }

    /// Whose crest an alert shows: the scorers', or else the followed team's.
    func crestTeam(for alert: MatchAlert) -> Team {
        let sides = [alert.match.home, alert.match.away]
        if alert.scorers.count == 1, let scorer = sides.first(where: { $0.id == alert.scorers[0] }) { return scorer }
        return sides.first(where: isFollowing) ?? alert.match.home
    }

    /// Today's matches for followed teams start open once they kick off. Everything else starts closed.
    func isOpen(_ match: Match) -> Bool {
        openOverrides[match.id] ?? startsOpen(match)
    }

    func startsOpen(_ match: Match) -> Bool {
        let isCurrent = match.isLive || (match.hasScore && calendar.isDate(match.kickoff, inSameDayAs: today))
        return isCurrent && isYours(match)
    }

    /// Closing the window unloads its pages, so it reopens at "now" unless a match is asked for.
    func windowChanged(isVisible: Bool, isClosed: Bool) {
        if isClosed {
            scrollRequest = nil
            expansion = nil
            isAsking = false
        }
        let hasAppeared = isVisible && !isWindowVisible
        isWindowVisible = isVisible
        if hasAppeared { checkIfStale() }
    }

    func toggleOpen(_ match: Match) { openOverrides[match.id] = !isOpen(match) }

    func showEarlier() { earlierDays += 7 }

    func jumpToNow() {
        show(.timeline)
        scrollRequest = ScrollRequest(matchID: nil)
    }

    /// Scrolls to a match and opens it.
    func reveal(matchID: Match.ID) {
        show(.timeline)
        showsFollowingOnly = false
        revealedMatch = matchID
        if let match = matches[matchID] {
            if startsOpen(match) { openOverrides[matchID] = true } else { expand(match, from: nil) }
        }
        if let kickoff = matches[matchID]?.kickoff,
           let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: kickoff), to: today).day {
            earlierDays = max(earlierDays, age)
        }
        scrollRequest = ScrollRequest(matchID: matchID)
    }

    // MARK: Loading

    /// Brings everything up to date. Asking again while that's happening waits for the same update.
    func refreshAll() async { await refresh(isFull: true) }

    private func refresh(isFull: Bool) async {
        if let refreshing { return await refreshing.value }
        let task = Task { await update(isFull: isFull) }
        refreshing = task
        await task.value
        refreshing = nil
    }

    private func update(isFull: Bool) async {
        isLoading = true
        defer { isLoading = false }
        let day = calendar.startOfDay(for: .now)
        let isNewDay = day != today
        if isNewDay {
            today = day
            forgetSums()
        }
        let failedMonths = await loadMonths()
        let current = currentMatches()
        // Now and then every competition is checked, in case a match was added or moved.
        let checksAll = isFull || isNewDay || current.isEmpty || !failures.isEmpty
            || Date.now.timeIntervalSince(lastFullCheck) > 1800
        let days = Set(current.map { calendar.startOfDay(for: $0.kickoff) } + [today]).sorted()
        let failed = failedMonths.union(await refresh(days: days, leagues: checksAll ? Set(League.allCases) : Set(current.map(\.league))))
        if failed != failures { failures = failed }
        failedChecks = failed.isEmpty ? 0 : failedChecks + 1
        if checksAll, failed.isEmpty { lastFullCheck = .now }
        await loadTables()
        // Ready before a followed team's page is opened.
        for league in Set(followedTeams.compactMap(mainLeague)) { await loadSeason(of: league) }
    }

    /// Matches being played or about to be. One that still hasn't started hours after its kick-off
    /// was never updated by the feed, so it doesn't count.
    private func currentMatches(at now: Date = .now) -> [Match] {
        matches.values.filter {
            $0.isLive || ($0.phase == .scheduled && (-3 * 3600..<600).contains($0.kickoff.timeIntervalSince(now)))
        }
    }

    /// Loads last month to next month for each competition, once a day or until it succeeds.
    /// Returns the competitions that failed.
    private func loadMonths() async -> Set<League> {
        let due = League.allCases.filter { monthsLoaded[$0] != today }
        guard !due.isEmpty else { return [] }
        let provider = provider
        // Counting from the 1st avoids skipping a short month from the 31st.
        let first = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let months = [-1, 0, 1].compactMap { calendar.date(byAdding: .month, value: $0, to: first) }
            .map { $0.addingTimeInterval(12 * 3600) }
        let loadedFor = today
        let results = await withTaskGroup(of: (League, [Match]?).self) { group in
            for league in due {
                for month in months {
                    group.addTask { (league, try? await provider.matches(in: league, monthOf: month)) }
                }
            }
            var loaded: [(League, [Match]?)] = []
            for await result in group { loaded.append(result) }
            return loaded
        }
        merge(results.flatMap { $0.1 ?? [] })
        let failed = Set(results.filter { $0.1 == nil }.map(\.0))
        for league in due where !failed.contains(league) { monthsLoaded[league] = loadedFor }
        return failed
    }

    /// Updates single days. Alerts come only from here: the monthly lists can lag behind.
    private func refresh(days: [Date], leagues: Set<League>) async -> Set<League> {
        let provider = provider
        let results = await withTaskGroup(of: (League, [Match]?).self) { group in
            for league in leagues {
                for day in days {
                    group.addTask { (league, try? await provider.matches(in: league, on: day)) }
                }
            }
            var loaded: [(League, [Match]?)] = []
            for await result in group { loaded.append(result) }
            return loaded
        }
        // Competitions that failed keep their last known scores.
        let fresh = results.flatMap { $0.1 ?? [] }
        merge(fresh)
        keepMenuBarTurning()
        if results.contains(where: { $0.1 != nil }) { lastUpdated = .now }

        // Goals are celebrated in the window even with their notifications turned off.
        var goals = tracker
        for goal in goals.update(with: fresh, enabled: [.goal]) {
            celebrate(goal)
            if !goal.scorers.isEmpty { showInMenuBar(MenuBarNews(match: goal.match.id, scorers: goal.scorers)) }
        }
        for match in tracker.reachedHalfTime(fresh) where halfTimesShown.insert(match).inserted { showInMenuBar(MenuBarNews(match: match)) }
        // Checked apart from goals, because one that arrives with the final whistle is reported only as full time.
        var endings = tracker
        endings.update(with: fresh, enabled: [.fullTime]).forEach { showInMenuBar(MenuBarNews(match: $0.match.id)) }
        for alert in tracker.update(with: fresh, enabled: enabledAlerts) where allowsAlerts && alert.match.involves(followedTeams) && !isMuted(alert.match) {
            onAlert?(alert)
        }
        return Set(results.filter { $0.1 == nil }.map(\.0))
    }

    /// Loads each league's table once a day, when one of its matches finishes, and again half an hour after that.
    private func loadTables() async {
        let now = Date.now
        let finished = Dictionary(grouping: todaysMatches.filter(\.isFinished), by: \.league).mapValues(\.count)
        let due = League.allCases.filter { league in
            if let tried = tableAttempts[league], now.timeIntervalSince(tried) < Self.tableRetryTime { return false }
            guard let load = tableLoads[league] else { return true }
            return load.day != today || load.finished != finished[league, default: 0]
                || (!load.isSettled && now.timeIntervalSince(load.at) > Self.settlingTime)
        }
        guard !due.isEmpty else { return }
        let provider = provider
        await withTaskGroup(of: (League, [Standing]?).self) { group in
            for league in due {
                tableAttempts[league] = now
                group.addTask { (league, try? await provider.table(of: league)) }
            }
            // A table that fails to load keeps its last known version.
            for await (league, table) in group {
                guard let table else { continue }
                if tables[league] != table { tables[league] = table }
                let count = finished[league, default: 0], last = tableLoads[league]
                let isRepeat = last?.day == today && last?.finished == count
                tableLoads[league] = TableLoad(day: today, finished: count, at: now, isSettled: count == 0 || isRepeat)
            }
        }
    }

    private static let settlingTime: TimeInterval = 1800
    private static let tableRetryTime: TimeInterval = 240

    /// When a table next needs loading: once settled, or to try again after a failure.
    private var nextTableLoad: Date? {
        League.allCases.compactMap { league in
            let retry = (tableAttempts[league] ?? .distantPast).addingTimeInterval(900)
            guard let load = tableLoads[league] else { return retry }
            return load.isSettled ? nil : max(load.at.addingTimeInterval(Self.settlingTime + 5), tableAttempts[league]! > load.at ? retry : .distantPast)
        }.min()
    }

    /// Loads the results from August up to the timeline's months, once a day.
    func loadSeason(of league: League) async {
        guard league != .championsLeague, seasonLoaded[league] != today else { return }
        let provider = provider, loadedFor = today
        let months = Self.seasonMonths(before: today, calendar: calendar)
        let results = await withTaskGroup(of: [Match]?.self) { group in
            for month in months { group.addTask { try? await provider.matches(in: league, monthOf: month) } }
            var loaded: [[Match]?] = []
            for await result in group { loaded.append(result) }
            return loaded
        }
        guard !results.contains(where: { $0 == nil }) else { return }
        seasonMatches[league] = results.flatMap { $0 ?? [] }.filter(\.isFinished)
        seasonLoaded[league] = loadedFor
    }

    /// The middle of each month from August to the one before last.
    static func seasonMonths(before today: Date, calendar: Calendar) -> [Date] {
        guard let start = seasonStart(for: today, calendar: calendar),
              let first = calendar.dateInterval(of: .month, for: today)?.start,
              let end = calendar.date(byAdding: .month, value: -1, to: first) else { return [] }
        return (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }.filter { $0 < end }
            .map { $0.addingTimeInterval(12 * 3600) }
    }

    /// 1 August, this year or last.
    private static func seasonStart(for day: Date, calendar: Calendar) -> Date? {
        let parts = calendar.dateComponents([.year, .month], from: day)
        guard let year = parts.year, let month = parts.month else { return nil }
        return calendar.date(from: DateComponents(year: month >= 8 ? year : year - 1, month: 8, day: 1))
    }

    /// Views ask for these every time they draw, so each is worked out once.
    func season(of teamID: Team.ID, in league: League) -> Season? {
        // Reading these makes a view draw again when they change, even if the answer was ready.
        _ = (matchesByLeague, seasonMatches, tables, today)
        if let ready = seasons[league]?[teamID] { return ready }
        let season = workOutSeason(of: teamID, in: league)
        seasons[league, default: [:]][teamID] = .some(season)
        return season
    }

    func week(in league: League) -> Week? {
        _ = (matchesByLeague, tables)
        if let ready = weeks[league] { return ready }
        let week = Week(matches: matches(in: league), table: tables[league] ?? [])
        weeks[league] = .some(week)
        return week
    }

    private func forgetSums() {
        seasons = [:]
        weeks = [:]
    }

    private func workOutSeason(of teamID: Team.ID, in league: League) -> Season? {
        guard let start = Self.seasonStart(for: today, calendar: calendar) else { return nil }
        // The timeline's copy of a match is the newer one.
        let all = Dictionary((seasonMatches[league] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            .merging(matches(in: league).map { ($0.id, $0) }) { $1 }
        return Season(teamID: teamID, matches: all.values.filter { $0.kickoff >= start }, table: tables[league] ?? [])
    }

    /// Loads a league's leading players when they're about to be shown, unless its table hasn't changed since.
    /// Keeps the last known list if this fails.
    func loadLeaders(of league: League) async {
        if let loaded = leadersLoaded[league], loaded >= tableLoads[league]?.at ?? .distantPast { return }
        guard let new = try? await provider.leaders(of: league) else { return }
        leaders[league] = new
        leadersLoaded[league] = .now
    }

    /// Whether the statistics were loaded after full time, so they won't change again.
    func hasFinalDetail(of match: Match) -> Bool { match.isFinished && finalDetails.contains(match.id) }

    /// Keeps the last known statistics if this fails.
    func loadDetail(of match: Match) async {
        guard let new = try? await provider.detail(of: match) else { return }
        details[match.id] = new
        if match.isFinished { finalDetails.insert(match.id) }
    }

    private func merge(_ updates: [Match]) {
        let merged = matches.merging(updates.map { ($0.id, $0) }) { $1 }
        if merged != matches { matches = merged }
    }

    #if DEBUG
    /// Adds a copy of a loaded match, as if the feed had just listed it.
    func addForTesting(id: Match.ID) {
        guard let match = matches(in: .premierLeague).first else { return }
        merge([Match(id: id, league: match.league, kickoff: match.kickoff, home: match.home, away: match.away, homeScore: 9, awayScore: 0,
                     shootout: nil, phase: match.phase, venue: nil, events: [])])
    }
    #endif

    // MARK: Polling

    func startPolling() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            var isFirst = true
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh(isFull: isFirst)
                isFirst = false
                let interval = self.pollInterval()
                // Stop macOS from slowing the app down in the background during matches.
                let activity = self.currentMatches().isEmpty ? nil : ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "Following live matches")
                let wait = Task { _ = try? await Task.sleep(for: interval) }
                self.waiting = wait
                await wait.value
                if let activity { ProcessInfo.processInfo.endActivity(activity) }
            }
        }
        Task { [weak self] in
            for await path in NWPathMonitor() {
                guard let self else { return }
                let isBack = path.status == .satisfied && !self.isOnline
                self.isOnline = path.status == .satisfied
                if isBack { self.checkSoon() }
            }
        }
        Task { [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification).map({ _ in true }) {
                self?.checkSoon()
            }
        }
    }

    /// Ends the wait before the next check.
    private func checkSoon() { waiting?.cancel() }

    /// Catches up when scores come back into view after being checked less often.
    func checkIfStale() {
        let age = lastUpdated.map { Date.now.timeIntervalSince($0) } ?? .infinity
        if age > (liveMatches.isEmpty ? 300 : 15) { checkSoon() }
    }

    /// Checks often during matches, then waits until shortly before the next one.
    func pollInterval(at now: Date = .now) -> Duration {
        if !isOnline { return .seconds(3600) } // Checks at once when the connection is back.
        let live = liveMatches
        if !live.isEmpty {
            // A feed that keeps failing gets a rest.
            if failedChecks > 2 { return .seconds(60) }
            // With nobody looking, no alerts due and nothing live in the menu bar, there's less hurry.
            let isAwaited = isWindowVisible || live.contains { $0.involves(followedTeams) } || menuBarMatches.contains(where: \.isLive)
            return .seconds(isAwaited ? 15 : 120)
        }
        if failedChecks > 0 { return .seconds(min(60 << min(failedChecks - 1, 4), 900)) }
        if !currentMatches(at: now).isEmpty { return .seconds(60) }

        // Hourly on a day with matches to come, because one can be moved.
        let coming = matches.values.filter { $0.phase == .scheduled && $0.kickoff > now }
        let isMatchDay = coming.contains { calendar.isDate($0.kickoff, inSameDayAs: now) }
        let kickoff = coming.map(\.kickoff).min()?.addingTimeInterval(-590)
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))?.addingTimeInterval(5)
        let next = [now.addingTimeInterval(isMatchDay ? 3600 : 6 * 3600), kickoff, midnight, nextTableLoad].compactMap(\.self).min() ?? now
        return .seconds(max(10, next.timeIntervalSince(now)))
    }
}
