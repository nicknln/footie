import SwiftUI

@main
struct FootballScoresApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var store: ScoreStore
    @State private var notifier: Notifier

    init() {
        let sample = UserDefaults.standard.bool(forKey: "sample")
        // Sample mode keeps its own followed teams and settings.
        let defaults = sample ? UserDefaults(suiteName: "FootballScoresSample") ?? .standard : .standard
        let store = ScoreStore(provider: sample ? SampleScoreProvider() : ESPNScoreProvider(),
                               isSample: sample, defaults: defaults)
        let notifier = Notifier()
        store.onAlert = { notifier.send($0, crestOf: store.crestTeam(for: $0), isSample: sample) }
        notifier.onMute = { store.setMuted($0, true) }
        _store = State(initialValue: store)
        _notifier = State(initialValue: notifier)
        // Unit tests run inside the app and shouldn't touch the network.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            notifier.activate()
            if !store.followedTeams.isEmpty, !store.isWelcoming, notifier.asksAtLaunch { notifier.requestPermission() }
            store.startPolling()
            // Not over the welcome or What's New, which use the same window.
            if !sample {
                let showsAlert = !store.isWelcoming && !store.isShowingNews && UserDefaults.standard.bool(forKey: "hidesSidebar")
                Task { await store.updates.keepChecking(showsAlert: showsAlert) }
            }
        }
    }

    var body: some Scene {
        Window("Football Scores", id: "main") {
            MainWindow().environment(store).environment(notifier)
        }
        .defaultSize(width: 1340, height: 880)
        .commands {
            CommandGroup(before: .sidebar) {
                SidebarMenuItem()
                FollowingMenuItem(store: store)
                HideScoresMenuItem(store: store)
                Button("Switch Light or Dark", systemImage: "circle.lefthalf.filled") { Appearance.toggle() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                ZoomMenuItems()
                Divider()
            }
            CommandGroup(after: .appInfo) { UpdateMenuItem(store: store) }
            // There is no help book, so the standard item would only show an error.
            CommandGroup(replacing: .help) { HelpMenuItems(store: store) }
            CommandMenu("Scores") {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refreshAll() } }
                    .keyboardShortcut("r")
                Divider()
                AskMenuItems(store: store)
                BackMenuItem(store: store)
                Button("Jump to Now", systemImage: "calendar.day.timeline.left") { store.jumpToNow() }
                    .keyboardShortcut("t")
                Divider()
                Button("Timeline") { store.show(.timeline) }
                    .keyboardShortcut("1")
                Button("This Week") { store.showWeek() }
                    .keyboardShortcut("6")
                ForEach(Array(League.allCases.enumerated()), id: \.element) { index, league in
                    Button(league.name) { store.show(.league(league)) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 2)")))
                }
            }
        }

        MenuBarExtra {
            MenuBarPanel().environment(store)
        } label: {
            MenuBarLabel(store: store, notifier: notifier)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environment(store).environment(notifier)
        }
    }
}

// These menu items are views of their own because they depend on values that change. Reading those
// in the app's body would make SwiftUI update every window and menu each time.

private struct AskMenuItems: View {
    @Environment(\.openWindow) private var openWindow
    let store: ScoreStore

    var body: some View {
        Button("Ask About Matches", systemImage: "bubble") { openWindow(id: "main"); store.startAsking() }
            .keyboardShortcut("f")
        Button("Ask by Voice", systemImage: "mic") { openWindow(id: "main"); store.askByVoice() }
            .keyboardShortcut("f", modifiers: [.command, .shift])
    }
}

private struct SidebarMenuItem: View {
    @AppStorage("hidesSidebar") private var hidesSidebar = false

    var body: some View {
        Button(hidesSidebar ? "Show Sidebar" : "Hide Sidebar", systemImage: "sidebar.leading") {
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .default) { hidesSidebar.toggle() }
        }
            .keyboardShortcut("s", modifiers: [.command, .control])
    }
}

private struct FollowingMenuItem: View {
    @Bindable var store: ScoreStore

    var body: some View {
        Toggle("Show Only Your Teams", systemImage: "star", isOn: $store.showsFollowingOnly)
            .keyboardShortcut("o", modifiers: [.command, .shift])
    }
}

private struct HideScoresMenuItem: View {
    @Bindable var store: ScoreStore

    var body: some View {
        Toggle("Hide Scores", systemImage: "eye.slash", isOn: $store.hidesScores)
            .keyboardShortcut("e", modifiers: [.command, .shift])
    }
}

private struct BackMenuItem: View {
    let store: ScoreStore

    var body: some View {
        Button("Back", systemImage: "chevron.left") { store.closeTeam() }
            .keyboardShortcut("[")
            .disabled(store.openTeam == nil)
    }
}

private struct UpdateMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    let store: ScoreStore

    var body: some View {
        Button("Check for Updates…", systemImage: "arrow.down.circle") {
            openWindow(id: "main")
            Task { await store.updates.check() }
        }
        .disabled(store.updates.isChecking || store.updates.installing != nil || store.isWelcoming)
    }
}

private struct HelpMenuItems: View {
    @Environment(\.openWindow) private var openWindow
    let store: ScoreStore

    var body: some View {
        Button("Show Welcome", systemImage: "hand.wave") {
            store.isWelcoming = true
            openWindow(id: "main")
        }
        Button("What's New", systemImage: "sparkles") {
            openWindow(id: "main")
            store.showNews()
        }
        Divider()
        // Sample mode shares some settings with the real app.
        Button("Reset Football Scores…", systemImage: "arrow.counterclockwise") {
            openWindow(id: "main")
            store.isConfirmingReset = true
        }
        .disabled(store.isSample || store.isWelcoming)
    }
}

/// Always on screen, so it also opens the window when a notification is clicked.
private struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow
    let store: ScoreStore
    let notifier: Notifier

    var body: some View {
        Group {
            if let match = store.menuBarMatch {
                Text(MenuBarScore.padded(match, among: store.menuBarMatches, isGoal: store.isMenuBarGoal, isLit: store.isGoalLit, hides: store.hides))
                    .accessibilityLabel((store.isMenuBarGoal && !store.hides(match) ? "Goal! " : "") + store.spoken(match))
            } else {
                Image(systemName: "soccerball")
                    .accessibilityLabel("Football Scores")
            }
        }
        .onAppear {
            notifier.onOpen = { id in
                store.reveal(matchID: id)
                openWindow(id: "main")
                NSApp.activate()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { Appearance.saved.apply() }

    /// Settings are saved as they change, so macOS can end the app at once when it quits.
    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.enableSuddenTermination()
    }

    /// Closing the window leaves the menu bar scores running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
