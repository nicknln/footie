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
                Picker("Live scores", selection: $store.cyclesMenuBar) {
                    Text("Cycle through your teams' matches").tag(true)
                    Text("Show one match").tag(false)
                }
            } header: {
                Text("Menu bar")
            }
            Section {
                ForEach(AlertKind.allCases) { kind in
                    Toggle(kind.name, isOn: Binding(
                        get: { store.enabledAlerts.contains(kind) },
                        set: { isOn in
                            store.setAlert(kind, enabled: isOn)
                            if isOn { notifier.requestPermission() }
                        }
                    ))
                }
            } header: {
                Text("Notify me about")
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
