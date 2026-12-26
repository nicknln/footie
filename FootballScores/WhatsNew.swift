import Foundation

/// What changed in one version of the app. Add one at the top for each version worth telling people about.
struct Release: Identifiable, Equatable {
    struct Change: Equatable {
        let symbol: String, title: String, text: String
    }
    let version: String
    let changes: [Change]
    var id: String { version }

    static let all = [
        Release(version: "2.4", changes: [
            Change(symbol: "bolt", title: "Faster goals",
                   text: "Scores are checked every 15 seconds during live matches, for every match in your menu bar, not just your teams'."),
        ]),
        Release(version: "2.3", changes: [
            Change(symbol: "figure.soccer", title: "Who scored, in the menu bar",
                   text: "GOAL! now names the scorer, and a scored penalty flashes PENALTY! instead."),
            Change(symbol: "pause.circle", title: "Half-time scores",
                   text: "A match shows straight away at half-time, the same as at full time."),
        ]),
        Release(version: "2.2", changes: [
            Change(symbol: "soccerball", title: "GOAL! in the menu bar",
                   text: "When someone scores, GOAL! flashes beside the new score. Goals that come together take turns."),
        ]),
        Release(version: "2.1", changes: [
            Change(symbol: "flag.checkered", title: "Full-time results in the menu bar",
                   text: "A match shows as soon as it finishes, then its result keeps taking turns until the end of the day."),
        ]),
        Release(version: "2.0", changes: [
            Change(symbol: "timer", title: "Choose how fast scores change",
                   text: "Show each match in the menu bar for anything from 5 seconds to 5 minutes. It's in Settings."),
        ]),
        Release(version: "1.9", changes: [
            Change(symbol: "menubar.rectangle", title: "All live scores in the menu bar",
                   text: "Choose in Settings to cycle through every live match. When someone scores, that match shows straight away."),
            Change(symbol: "bell.badge", title: "One switch for notifications",
                   text: "Allow notifications, in Settings, shows whether they're on and turns them on or off together."),
            Change(symbol: "cursorarrow.rays", title: "Clearer menu bar buttons",
                   text: "Open Football Scores and Quit light up when you point at them."),
        ]),
        Release(version: "1.8", changes: [
            Change(symbol: "menubar.rectangle", title: "Every match in the menu bar",
                   text: "Your teams' live matches take turns in the menu bar, and a goal shows straight away. Choose one match in Settings if you prefer."),
        ]),
        Release(version: "1.7", changes: [
            Change(symbol: "house.fill", title: "Home or away",
                   text: "Matches show whether your team is at home or away. Open any match to see both sides."),
        ]),
        Release(version: "1.6", changes: [
            Change(symbol: "calendar", title: "Clearer match details",
                   text: "Open a match to see its date, ground and competition badge at a glance."),
        ]),
        Release(version: "1.5", changes: [
            Change(symbol: "sparkles.rectangle.stack", title: "Updates in the sidebar",
                   text: "New versions appear above Settings, with what's new and a button to update."),
            Change(symbol: "clock.arrow.circlepath", title: "More dependable checks",
                   text: "Football Scores looks for updates once a day while it's open, and no longer runs into GitHub's hourly limit."),
        ]),
        Release(version: "1.4", changes: [
            Change(symbol: "arrow.down.circle", title: "Updates in one click",
                   text: "New versions now download, install and reopen by themselves, without leaving the app."),
        ]),
        Release(version: "1.3", changes: [
            Change(symbol: "arrow.down.circle", title: "Updates find you",
                   text: "Football Scores looks for a new version each time it opens, and only tells you if there is one."),
        ]),
        Release(version: "1.2", changes: [
            Change(symbol: "moon", title: "Dark mode in one click",
                   text: "Click the moon at the top right, or press ⇧⌘D, to switch between light and dark."),
        ]),
        Release(version: "1.1", changes: [
            Change(symbol: "mic", title: "Ask out loud",
                   text: "Press ⇧⌘F and say your question. Press Return to send it straight away."),
            Change(symbol: "number", title: "Smarter answers",
                   text: "Ask how many points apart two teams are, who's third, or which club a player is at."),
            Change(symbol: "star", title: "Following feels better",
                   text: "Teams come and go at once, with a burst of their colours when you follow them."),
            Change(symbol: "arrow.down.circle", title: "Check for updates",
                   text: "Choose Football Scores > Check for Updates to see if there's a newer version."),
            Change(symbol: "arrow.counterclockwise", title: "Start afresh",
                   text: "Choose Help > Reset Football Scores to clear your settings and see the welcome again."),
        ]),
    ]

    /// The version of the app that's running.
    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    /// Versions the user hasn't read about, up to the one running. Nothing was recorded before 1.1.
    static func unread(since seen: String?, current: String = current, in releases: [Release] = all) -> [Release] {
        releases.filter { PublishedVersion.isNewer($0.version, than: seen ?? "1.0") && !PublishedVersion.isNewer($0.version, than: current) }
    }
}
