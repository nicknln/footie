import SwiftUI

/// The sidebar, beside the timeline, a league or a team.
struct MainWindow: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hidesSidebar") private var hidesSidebar = false

    private static let sidebarWidth: CGFloat = 220

    var body: some View {
        @Bindable var store = store
        NavigationSplitView(columnVisibility: columns) {
            Sidebar()
                .navigationSplitViewColumnWidth(Self.sidebarWidth)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            Pages()
                // On this column, because a minimum on the whole window makes the sidebar jump as it opens.
                .frame(minWidth: 680, minHeight: 520)
                .background(SidebarLock(width: Self.sidebarWidth))
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
                .overlay { AskOverlay() }
        }
        .showsFollowBursts()
        .sheet(isPresented: $store.isWelcoming) { Welcome().showsFollowBursts().interactiveDismissDisabled() }
        .sheet(isPresented: $store.isShowingNews) { WhatsNewSheet() }
        .modifier(UpdateAlert(updates: store.updates))
        .alert("Reset Football Scores?", isPresented: $store.isConfirmingReset) {
            Button("Reset", role: .destructive) { FactoryReset.run(store) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This unfollows your teams and clears all your settings, then shows the welcome again. You can't undo it.")
        }
    }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding { hidesSidebar ? .detailOnly : .all } set: { hidesSidebar = $0 == .detailOnly }
    }

    private var title: String { store.openTeam?.shortName ?? store.page.name.capitalizedFirst }

    private var subtitle: String {
        if store.openTeam != nil { return "" }
        if case .league(let league) = store.page { return "\(league.region), \(League.season(on: store.today))" }
        if store.isSample { return "Sample data" }
        return store.errorMessage
            ?? store.lastUpdated.map { "Updated \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        @Bindable var store = store
        ToolbarItem(placement: .navigation) {
            Button(hidesSidebar ? "Show Sidebar" : "Hide Sidebar", systemImage: "sidebar.leading") {
                withAnimation(reduceMotion ? nil : .default) { hidesSidebar.toggle() }
            }
            .help(hidesSidebar ? "Show Sidebar" : "Hide Sidebar")
        }
        // Always there, because adding or removing a toolbar item makes macOS lay out the whole toolbar again.
        ToolbarItem(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { store.closeTeam() }
                .disabled(store.openTeam == nil)
                .help(store.openTeam == nil ? "Back" : "Back to \(store.previousTeam?.shortName ?? store.page.name)")
        }
        if store.openTeam == nil, store.page == .timeline {
            ToolbarItem {
                Picker("Show", selection: $store.showsFollowingOnly) {
                    Text("All").tag(false)
                    Text("Following").tag(true)
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem { Button("Jump to Now") { store.jumpToNow() } }
        }
        ToolbarItem {
            Toggle("Hide Scores", systemImage: "eye.slash", isOn: $store.hidesScores)
                .help(store.hidesScores ? "Show Scores" : "Hide Scores")
        }
        ToolbarItem { AppearanceButton() }
        ToolbarItem {
            Button("Ask", systemImage: store.isAsking ? "bubble.fill" : "bubble") { store.startAsking() }.help("Ask (⌘F)")
        }
    }
}

/// The timeline, league and team pages. Apart from the window, so that showing or hiding the
/// sidebar doesn't update them all.
private struct Pages: View {
    @Environment(ScoreStore.self) private var store
    /// The last league opened. It stays loaded for coming back to, but only one at a time, because
    /// each takes over 10 MB.
    @State private var league: League?
    @State private var isWindowOpen = true

    var body: some View {
        ZStack {
            if isWindowOpen { pages } else { Color.clear }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { Zoom.shared.fit(width: $0) }
        .onChange(of: store.page, initial: true) { _, page in
            if case .league(let opened) = page { league = opened }
        }
        .background(WindowWatcher { state in
            isWindowOpen = state != .closed
            store.windowChanged(isVisible: state == .visible, isClosed: state == .closed)
            // Reopens on the current page without the one behind it.
            if state == .closed, store.page != league.map(ScoreStore.Page.league) { league = nil }
        })
    }

    @ViewBuilder private var pages: some View {
        KeptPage(isShown: store.openTeam == nil && store.page == .timeline) { TimelineView() }
        if let league {
            KeptPage(isShown: store.openTeam == nil && store.page == .league(league)) {
                LeagueOverview(league: league).padding(12).background(Palette.window)
            }
            .id(league)
        }
        KeptPage(isShown: store.openTeam != nil) { OpenTeamPage() }
    }
}

/// The open team's page. Its place in the window is permanent, because adding or removing a page
/// makes macOS update the whole window.
private struct OpenTeamPage: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        ZStack {
            Palette.window
            if let team = store.openTeam { TeamPage(team: team).id(team.id) }
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Offers a newer version above Settings, with what's new in it.
private struct UpdateCard: View {
    let updates: UpdateChecker

    var body: some View {
        if let new = updates.card {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 0) {
                    Text("Version \(new.version) is ready").fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Button { updates.closeCard() } label: {
                        Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                            .frame(width: 24, height: 24).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help("Hide Until Next Time").accessibilityLabel("Hide Update")
                    .padding(.trailing, -6)
                }
                Text("You have \(Release.current). \(new.summary ?? "")")
                    .font(.callout).foregroundStyle(Palette.secondaryText).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Button("Update Now") { Task { await updates.install(new.version) } }
                    .buttonStyle(.borderedProminent).controlSize(.small).padding(.top, 5)
                    .help("Download version \(new.version), then reopen the app")
            }
            .padding(EdgeInsets(top: 6, leading: 12, bottom: 12, trailing: 10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.1)) }
            .accessibilityElement(children: .contain)
        }
    }
}

/// Opens Settings from the bottom of the sidebar, always in view however long the list is.
private struct SettingsButton: View {
    @State private var isHovering = false

    var body: some View {
        SettingsLink {
            Label("Settings", systemImage: "gearshape")
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .background(.primary.opacity(isHovering ? 0.08 : 0), in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Settings (⌘,)")
    }
}

/// Apple's own sidebar list, so its row size, text and highlight follow the Mac's settings.
private struct Sidebar: View {
    enum Item: Hashable { case timeline, league(League), team(Team.ID) }

    @Environment(ScoreStore.self) private var store
    @Environment(\.sidebarRowSize) private var rowSize
    @State private var isPicking = false

    var body: some View {
        let live = store.shownLiveMatches
        let teams = store.followedTeamList
        List(selection: selection) {
            row("Timeline", live: live.count) {
                Image(systemName: "calendar.day.timeline.left")
            }
            .tag(Item.timeline)
            Section("Leagues") {
                ForEach(League.allCases.filter(store.leagues.contains)) { league in
                    row(league.name, live: live.count { $0.league == league }) { Crest(team: league.badge, size: iconSize) }
                        .tag(Item.league(league))
                }
            }
            Section {
                ForEach(teams) { team in
                    teamRow(team, live: live.count { $0.involves([team.id]) }).tag(Item.team(team.id))
                }
                if teams.isEmpty {
                    Button("Add Your Teams") { isPicking = true }.buttonStyle(.link)
                }
            } header: {
                HStack {
                    Text("Your teams")
                    Spacer()
                    Button { isPicking = true } label: {
                        Image(systemName: "star").frame(width: 24, height: 20).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Add or Remove Teams").accessibilityLabel("Add or Remove Teams")
                    .popover(isPresented: $isPicking, arrowEdge: .trailing) { TeamPicker().showsFollowBursts() }
                    // Lines up with the stars in the rows below, which are inset further than a header.
                    .padding(.trailing, 14)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                UpdateCard(updates: store.updates)
                SettingsButton()
            }
            .padding(10)
        }
    }

    /// Nothing is selected on the page of a team that isn't listed, so every row still leads somewhere.
    private var selection: Binding<Item?> {
        Binding {
            if let team = store.openTeam { return store.isFollowing(team) ? .team(team.id) : nil }
            switch store.page {
            case .timeline: return .timeline
            case .league(let league): return .league(league)
            }
        } set: { item in
            switch item {
            case .timeline: store.show(.timeline)
            case .league(let league): store.show(.league(league))
            case .team(let id): if let team = store.followedTeamList.first(where: { $0.id == id }) { store.showOnly(team) }
            case nil: break
            }
        }
    }

    private var iconSize: CGFloat {
        switch rowSize {
        case .small: 16
        case .large: 24
        default: 20
        }
    }

    private func row(_ text: String, live: Int, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 6) {
            Label { Text(text).lineLimit(1) } icon: { icon() }
            Spacer(minLength: 0)
            if live > 0 {
                Text("\(live)").font(.callout).fontWeight(.semibold).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color(red: 0.8, green: 0.18, blue: 0.2), in: .rect(cornerRadius: 5))
                    .accessibilityLabel("\(live) live")
            }
        }
    }

    /// A team with its star, which unfollows it.
    private func teamRow(_ team: Team, live: Int) -> some View {
        HStack(spacing: 4) {
            row(team.shortName, live: live) { Crest(team: team, size: iconSize) }
            FollowButton(team: team) { isFollowing in
                FollowStar(isFollowing: isFollowing).frame(width: 24, height: 22).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Unfollow \(team.shortName)")
            .accessibilityInputLabels(["Unfollow \(team.shortName)"])
            .accessibilityLabel("Unfollow \(team.name)")
        }
    }
}

/// Switches between light and dark. A view of its own, so a change redraws only this button.
private struct AppearanceButton: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let title = scheme == .dark ? "Light Mode" : "Dark Mode"
        Button(title, systemImage: scheme == .dark ? "sun.max" : "moon") { Appearance.toggle() }.help(title)
    }
}

/// Says what a check for updates found, and shows an update being installed.
private struct UpdateAlert: ViewModifier {
    @Bindable var updates: UpdateChecker

    func body(content: Content) -> some View {
        content
            .alert(updates.result?.title ?? "", isPresented: Binding { updates.result != nil } set: { if !$0 { updates.result = nil } }, presenting: updates.result) { result in
                if case .available(let version) = result {
                    Button("Update Now") { Task { await updates.install(version) } }
                    Button("Not Now", role: .cancel) {}
                } else {
                    Button("OK") {}
                }
            } message: { Text($0.message) }
            .sheet(isPresented: .constant(updates.installing != nil)) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Updating to Football Scores \(updates.installing ?? "")…").font(.headline)
                    ProgressView().progressViewStyle(.linear).accessibilityLabel("Updating")
                    Text("The app reopens by itself when it's done.").foregroundStyle(Palette.secondaryText)
                    Button("Cancel", role: .cancel) { updates.cancelInstall() }.disabled(updates.isFinishing)
                        .keyboardShortcut(.cancelAction).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(20).frame(width: 380).interactiveDismissDisabled()
            }
    }
}
