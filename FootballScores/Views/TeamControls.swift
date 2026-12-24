import SwiftUI

/// The parts of a team's page.
enum TeamSection: String, CaseIterable, Identifiable {
    case overview = "Overview", results = "Results", fixtures = "Fixtures", table = "Table"
    var id: Self { self }
}

/// Glass controls that float over a team's page. "More" opens out into three further buttons.
struct TeamControls: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space
    @State private var isOpen = false
    @State private var showsAlerts = false
    let team: Team
    @Binding var selection: TeamSection

    var body: some View {
        GlassEffectContainer(spacing: z(8)) {
            HStack(spacing: z(8)) {
                HStack(spacing: 0) { ForEach(TeamSection.allCases) { tab($0) } }
                    .padding(z(4))
                    .glassEffect(.regular.interactive(), in: .capsule).glassEffectID("sections", in: space)
                    .accessibilityElement(children: .contain).accessibilityLabel("Team page")
                if isOpen {
                    let isFollowing = store.isFollowing(team)
                    let name = isFollowing ? "Unfollow \(team.shortName)" : "Follow \(team.shortName)"
                    FollowButton(team: team, animation: .bouncy(duration: 0.4)) { roundIcon($0 ? "star.fill" : "star") }
                        .modifier(RoundGlass(name: name))
                    .glassEffectID("star", in: space)
                    round(store.hidesScores ? "eye" : "eye.slash", store.hidesScores ? "Show Scores" : "Hide Scores") { store.hidesScores.toggle() }
                        .glassEffectID("eye", in: space)
                    round("bell", "Notifications") { showsAlerts = true }
                        .popover(isPresented: $showsAlerts, arrowEdge: .top) { AlertChoices().padding(16) }
                        .glassEffectID("bell", in: space)
                }
                round(isOpen ? "xmark" : "ellipsis", isOpen ? "Fewer Controls" : "More Controls") { isOpen.toggle() }
                    .glassEffectID("more", in: space)
            }
        }
    }

    private func tab(_ section: TeamSection) -> some View {
        Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { selection = section } } label: {
            Text(section.rawValue).fontWeight(.medium).padding(.horizontal, z(12)).frame(height: z(32)).contentShape(.capsule)
                .background {
                    if selection == section { Capsule().fill(.primary.opacity(0.14)).matchedGeometryEffect(id: "selection", in: space) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == section ? .isSelected : [])
    }

    private func round(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(reduceMotion ? nil : .bouncy(duration: 0.4)) { action() } } label: {
            roundIcon(icon)
        }
        .modifier(RoundGlass(name: name))
    }

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name).font(.z(.title3)).contentTransition(.symbolEffect(.replace))
            .frame(width: z(40), height: z(40)).contentShape(.circle)
    }
}

private struct RoundGlass: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        content.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).help(name).accessibilityLabel(name)
    }
}

/// Which notifications to send, the same choices as in Settings.
private struct AlertChoices: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notify me about my teams").font(.headline)
            ForEach(AlertKind.allCases) { kind in
                Toggle(kind.name, isOn: Binding { store.enabledAlerts.contains(kind) } set: { store.setAlert(kind, enabled: $0) })
            }
        }
        .fixedSize()
    }
}
