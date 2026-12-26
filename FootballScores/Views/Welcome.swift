import SwiftUI

/// Shown the first time the app opens: how it looks, which leagues and teams, alerts, and the AI features.
struct Welcome: View {
    enum Step: Int, CaseIterable { case look, leagues, teams, alerts, intelligence }
    @Environment(ScoreStore.self) private var store
    @Environment(Notifier.self) private var notifier
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Step.look
    @State private var goesBack = false
    @State private var picked: Set<League> = []
    /// True once macOS has been asked, so the button never waits for an answer.
    @State private var hasAsked = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .look: LookStep()
                case .leagues: LeagueStep(picked: $picked)
                case .teams: TeamStep(leagues: League.allCases.filter { picked.isEmpty || picked.contains($0) })
                case .alerts: AlertStep(hasAsked: hasAsked)
                case .intelligence: AIStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(reduceMotion ? .opacity : .push(from: goesBack ? .leading : .trailing))
            .id(step)
            footer
        }
        .frame(width: 720, height: 600)
        .background(Palette.window)
        .onAppear { if store.hasChosenLeagues { picked = store.leagues } }
        .task { await notifier.refreshPermission() }
        // Notifications may have just been turned on in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await notifier.refreshPermission() }
        }
    }

    /// Whether this step can still ask macOS for permission.
    private var canAsk: Bool { !notifier.isAllowed && notifier.problem == nil && !hasAsked }

    private var footer: some View {
        HStack(spacing: 10) {
            if step == .look {
                Button("Skip Setup") { store.finishWelcome() }.buttonStyle(.link)
            } else {
                Button("Back") { move(-1) }
            }
            Spacer()
            if step == .alerts, canAsk {
                Button("Not Now") {
                    notifier.asksAtLaunch = false
                    move(1)
                }
            }
            Button(action: next) { Text(nextTitle).frame(minWidth: 84) }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .overlay {
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { item in
                    Circle().fill(item == step ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .background(Palette.card)
        .overlay(alignment: .top) { Divider() }
    }

    private var nextTitle: String {
        switch step {
        case .teams where store.followedTeams.isEmpty: "Skip for Now"
        case .leagues where picked.isEmpty: "Show All Leagues"
        case .alerts: canAsk ? "Turn On Notifications" : "Continue"
        case .intelligence: "Start Watching"
        default: "Continue"
        }
    }

    private func next() {
        if step == .alerts, canAsk {
            hasAsked = true
            notifier.requestPermission()
        } else if step == .intelligence {
            store.setLeagues(picked)
            store.finishWelcome()
        } else {
            move(1)
        }
    }

    private func move(_ by: Int) {
        goesBack = by < 0
        withAnimation(reduceMotion ? nil : .snappy) { step = Step(rawValue: step.rawValue + by) ?? step }
    }
}

private struct StepTitle: View {
    let title: String, text: String
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.title3).foregroundStyle(Palette.secondaryText).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 540)
    }
}

// MARK: Look

private struct LookStep: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 92, height: 92).accessibilityHidden(true)
                StepTitle(title: "Welcome to Football Scores", text: "Four quick choices and you're ready. First, how should it look?")
            }
            HStack(spacing: 18) {
                ForEach(Appearance.allCases) { item in
                    Button { appearance = item } label: {
                        VStack(spacing: 10) {
                            picture(item).frame(width: 176, height: 116).clipShape(.rect(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
                                .padding(4)
                                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(appearance == item ? Palette.accent : .clear, lineWidth: 3) }
                            Label(item.name, systemImage: appearance == item ? "checkmark.circle.fill" : "circle")
                                .fontWeight(appearance == item ? .semibold : .regular)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(item.name).accessibilityAddTraits(appearance == item ? .isSelected : [])
                }
            }
            Text("You can change this at any time in Settings.").font(.callout).foregroundStyle(Palette.secondaryText)
        }
        .onChange(of: appearance) { withAnimation { appearance.apply() } }
    }

    @ViewBuilder private func picture(_ item: Appearance) -> some View {
        switch item {
        case .light: Miniature().environment(\.colorScheme, .light)
        case .dark: Miniature().environment(\.colorScheme, .dark)
        case .system:
            ZStack {
                Miniature().environment(\.colorScheme, .light)
                Miniature().environment(\.colorScheme, .dark).mask(alignment: .trailing) { Rectangle().frame(width: 88) }
            }
        }
    }
}

/// A tiny drawing of the app's window.
private struct Miniature: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let isDark = scheme == .dark
        let card = isDark ? Color(white: 0.17) : .white, line = isDark ? Color(white: 0.42) : Color(white: 0.78)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach([24, 30, 20, 26, 18], id: \.self) { Capsule().fill(line).frame(width: $0, height: 4) }
                Spacer()
            }
            .padding(8).frame(width: 46, alignment: .leading).background(isDark ? Color(white: 0.13) : Color(white: 0.96))
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(card).frame(height: 18).overlay { Capsule().fill(line).frame(width: 60, height: 4) }
                HStack(spacing: 0) { Color(red: 0.72, green: 0.09, blue: 0.1); Color(white: 0.08).frame(width: 24); Color(red: 0.1, green: 0.27, blue: 0.62) }
                    .frame(height: 24).clipShape(.rect(cornerRadius: 4))
                RoundedRectangle(cornerRadius: 4).fill(card).overlay { VStack(spacing: 7) { ForEach([70, 56, 66], id: \.self) { Capsule().fill(line).frame(width: $0, height: 4) } } }
            }
            .padding(8).background(isDark ? Color(white: 0.08) : Color(white: 0.91))
        }
    }
}

// MARK: Leagues

private struct LeagueStep: View {
    @Binding var picked: Set<League>

    var body: some View {
        VStack(spacing: 30) {
            StepTitle(title: "Which leagues do you watch?", text: "Pick as many as you like. These fill your timeline and sidebar.")
            LazyVGrid(columns: [GridItem(.fixed(270), spacing: 16), GridItem(.fixed(270))], spacing: 16) {
                ForEach(League.allCases) { league in
                    let isOn = picked.contains(league)
                    Button { picked.formSymmetricDifference([league]) } label: {
                        HStack(spacing: 14) {
                            Crest(team: league.badge, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(league.name).font(.title3).fontWeight(.semibold)
                                Text(league.region).foregroundStyle(Palette.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2)
                                .foregroundStyle(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.tertiary))
                        }
                        .padding(16).frame(height: 96).background(Palette.card, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? Palette.accent : .clear, lineWidth: 3) }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(league.name).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: Teams

private struct TeamStep: View {
    @Environment(ScoreStore.self) private var store
    @State private var search = ""
    let leagues: [League]

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(title: "Who do you support?", text: "Your teams get their own page, a preview of every match and goal alerts.")
            TextField("Search teams", text: $search).textFieldStyle(.roundedBorder).controlSize(.large).frame(width: 320)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(leagues) { league in
                        let teams = teams(in: league)
                        if !teams.isEmpty {
                            Text(league.name).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                                ForEach(teams) { tile($0) }
                            }
                        }
                    }
                    if leagues.allSatisfy({ teams(in: $0).isEmpty }) {
                        Text(emptyText).foregroundStyle(Palette.secondaryText).frame(maxWidth: .infinity).padding(40)
                    }
                }
                .padding(.horizontal, 28).padding(.bottom, 20)
            }
        }
        .padding(.top, 28)
    }

    private var emptyText: String {
        if !store.tables.isEmpty { return "No teams found." }
        return store.errorMessage == nil ? "Loading teams…" : "Couldn't load teams. You can add them later from the sidebar."
    }

    private func teams(in league: League) -> [Team] {
        (store.tables[league] ?? []).map(\.team)
            .filter { team in
                // A club in two chosen leagues is listed once, under its own.
                let home = store.mainLeague(of: team.id)
                return (home == league || home.map { !leagues.contains($0) } ?? true) && (search.isEmpty || team.name.localizedStandardContains(search))
            }
            .sorted { $0.shortName < $1.shortName }
    }

    private func tile(_ team: Team) -> some View {
        let isOn = store.isFollowing(team)
        return FollowButton(team: team, asksPermission: false, animation: .snappy, star: .center) { isOn in
            VStack(spacing: 7) {
                CrestDisc(team: team, size: 50)
                Text(team.shortName).font(.callout).fontWeight(isOn ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? .white : .primary)
            }
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 98)
            .background(isOn ? Club.color(team) : Palette.card, in: .rect(cornerRadius: 12))
            .overlay(alignment: .topTrailing) { if isOn { Image(systemName: "star.fill").foregroundStyle(.yellow).padding(8) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(team.name).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Notifications

private struct AlertStep: View {
    @Environment(ScoreStore.self) private var store
    @Environment(Notifier.self) private var notifier
    let hasAsked: Bool

    var body: some View {
        let team = store.followedTeamList.first
        VStack(spacing: 24) {
            StepTitle(title: "Never miss a goal", text: team == nil ? "Get an alert when teams you follow play. You haven't picked any yet, but you can at any time."
                      : "Get an alert when \(names) play, even with the window closed.")
            banner(team?.shortName ?? "Your team")
            VStack(spacing: 0) {
                ForEach(AlertKind.allCases) { kind in
                    Toggle(isOn: Binding { store.sends(kind) } set: { store.setAlert(kind, enabled: $0) }) {
                        HStack(spacing: 12) {
                            Image(systemName: symbol(kind)).font(.title3).foregroundStyle(Palette.accent).frame(width: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.name).fontWeight(.medium)
                                Text(detail(kind)).font(.callout).foregroundStyle(Palette.secondaryText)
                            }
                            Spacer()
                        }
                    }
                    .toggleStyle(.switch).padding(.horizontal, 16).frame(height: 54)
                    if kind != AlertKind.allCases.last { Divider().padding(.leading, 54) }
                }
            }
            .frame(width: 440).background(Palette.card, in: .rect(cornerRadius: 12))
            status.frame(height: 24)
        }
    }

    @ViewBuilder private var status: some View {
        if notifier.isAllowed, !store.allowsAlerts {
            Button("Turn On Notifications") { store.setAllowsAlerts(true) }
        } else if notifier.isAllowed {
            Label("Notifications are on", systemImage: "checkmark.circle.fill").foregroundStyle(.live).fontWeight(.semibold)
        } else if let problem = notifier.problem {
            HStack {
                Label(problem.message, systemImage: "exclamationmark.triangle")
                if problem == .turnedOff { Button("Open System Settings") { notifier.openSystemSettings() } }
            }
        } else {
            Label(hasAsked ? "Choose Allow in the message from macOS" : "macOS will ask you to allow notifications", systemImage: "info.circle")
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private var names: String {
        let teams = store.followedTeamList.map(\.shortName)
        return teams.count > 3 ? "your \(teams.count) teams" : teams.formatted(.list(type: .and))
    }

    /// What an alert looks like.
    private func banner(_ name: String) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text("\(name) goal!").fontWeight(.semibold); Spacer(); Text("now").font(.callout).foregroundStyle(Palette.secondaryText) }
                Text("\(name) 2–1, 67 minutes")
            }
        }
        .padding(14).frame(width: 370).background(Palette.card, in: .rect(cornerRadius: 18)).shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .accessibilityElement(children: .combine).accessibilityLabel("Example alert")
    }

    private func symbol(_ kind: AlertKind) -> String {
        switch kind { case .kickoff: "clock"; case .goal: "soccerball"; case .fullTime: "flag.checkered" }
    }
    private func detail(_ kind: AlertKind) -> String {
        switch kind { case .kickoff: "When the match starts"; case .goal: "Every goal, and any that are ruled out"; case .fullTime: "The final score" }
    }
}

// MARK: Apple's AI

private struct AIStep: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        let isReady = AppleAI.shared.isAvailable
        VStack(spacing: 24) {
            StepTitle(title: "A little help from Apple Intelligence", text: "It runs on your Mac, so your questions stay private.")
            VStack(spacing: 12) {
                feature("text.magnifyingglass", .blue, "Ask in your own words", "Click the speech bubble at the top right, or press ⌘F. You can type or speak.") {
                    example("“When do \(store.followedTeamList.first?.shortName ?? "Spurs") play next?”")
                }
                feature("text.quote", .purple, "Match recaps", "Click any finished match for a short summary of what happened.") {
                    example("Who scored, when, and how it ended")
                }
                feature("eye.slash", .orange, "Should I watch it?", "Hide scores with ⇧⌘E, then see if a match is worth your time, without spoilers.") {
                    Text("Must watch").font(.callout).fontWeight(.semibold).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Color(red: 0.13, green: 0.5, blue: 0.26), in: .capsule)
                }
            }
            .frame(width: 580)
            Label(isReady ? "Apple Intelligence is on and ready" : "Apple Intelligence is off, so the app writes simpler summaries itself. Turn it on in System Settings.",
                  systemImage: isReady ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(isReady ? AnyShapeStyle(.live) : AnyShapeStyle(Palette.secondaryText)).fontWeight(isReady ? .semibold : .regular)
        }
    }

    private func example(_ text: String) -> some View {
        Text(text).font(.callout).padding(.horizontal, 10).padding(.vertical, 4).background(Palette.raised, in: .capsule)
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ text: String, @ViewBuilder example: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.white).frame(width: 44, height: 44).background(color.gradient, in: .rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
                example().padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
        .padding(16).background(Palette.card, in: .rect(cornerRadius: 12)).accessibilityElement(children: .combine)
    }
}
