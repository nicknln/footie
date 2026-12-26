import SwiftUI

struct SettingsView: View {
    @Environment(ScoreStore.self) private var store
    @Environment(Notifier.self) private var notifier
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                ForEach(League.allCases) { league in
                    let isOn = store.leagues.contains(league)
                    Toggle(league.name, isOn: Binding { isOn } set: { _ in store.setLeagues(store.leagues.symmetricDifference([league])) })
                        .disabled(isOn && store.leagues.count == 1)
                }
            } header: {
                Text("Leagues")
            } footer: {
                Text("Shown in the timeline and sidebar. Your teams' matches always show.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Scores", selection: $store.menuBarChoice) {
                    ForEach(MenuBarChoice.allCases) { Text($0.name).tag($0) }
                }
                if store.menuBarChoice != .one {
                    Picker("Show each match for", selection: $store.menuBarSeconds) {
                        ForEach(ScoreStore.menuBarTimes, id: \.self) { seconds in
                            Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))).tag(seconds)
                        }
                    }
                }
            } header: {
                Text("Menu bar")
            } footer: {
                Text(store.menuBarChoice == .one
                    ? "Your teams' live match, or their latest result today."
                    : "Live scores and today's results. Goals, half-time and full time show straight away.")
                    .foregroundStyle(.secondary)
            }
            // On only if macOS allows them too, so the switch never says one thing while the Mac does another.
            let sendsAlerts = store.allowsAlerts && notifier.isAllowed
            Section {
                Toggle("Allow notifications", isOn: Binding { sendsAlerts } set: { isOn in
                    store.setAllowsAlerts(isOn)
                    if isOn { notifier.requestPermission() }
                })
                ForEach(AlertKind.allCases) { kind in
                    Toggle(kind.name, isOn: Binding(
                        get: { store.enabledAlerts.contains(kind) },
                        set: { isOn in
                            store.setAlert(kind, enabled: isOn)
                            if isOn { notifier.requestPermission() }
                        }
                    ))
                    .disabled(!sendsAlerts)
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("For matches involving teams you follow, while Football Scores is running.")
                    .foregroundStyle(.secondary)
            }
            if let problem = notifier.problem {
                Section {
                    LabeledContent {
                        if problem == .turnedOff {
                            Button("Open System Settings") { notifier.openSystemSettings() }
                        }
                    } label: {
                        Label(problem.message, systemImage: "exclamationmark.triangle")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .scrollIndicators(.never)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: appearance) { appearance.apply() }
        .task { await notifier.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await notifier.refreshPermission() }
        }
    }
}
