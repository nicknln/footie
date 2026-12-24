import SwiftUI

/// Questions to click on This Week, with the answer underneath.
struct QuickQuestions: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chosen: QuickQuestion?
    @State private var teamID: Team.ID?
    let league: League

    var body: some View {
        let teams = store.followedTeamList
        let team = teams.first { $0.id == teamID } ?? teams.first
        let questions = (team.map(QuickQuestion.about) ?? []) + QuickQuestion.about(league)
        VStack(alignment: .leading, spacing: z(12)) {
            HStack {
                Text("Quick questions").font(.z(.headline)).accessibilityAddTraits(.isHeader)
                Spacer()
                if teams.count > 1, let team {
                    Picker("Team", selection: Binding { team.id } set: { teamID = $0; chosen = nil }) {
                        ForEach(teams) { Text($0.shortName).tag($0.id) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            Flow(spacing: z(8)) {
                ForEach(questions, id: \.self) { chip($0) }
                Button("Ask something else…") { store.startAsking() }.buttonStyle(ChipStyle(isOn: false))
            }
            if let chosen, questions.contains(chosen) { answer(store.answer(chosen)).id(chosen) }
        }
        .padding(z(20)).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }

    private func chip(_ question: QuickQuestion) -> some View {
        let isOn = question == chosen
        return Button(question.title(in: store)) {
            withAnimation(reduceMotion ? nil : .snappy) { chosen = isOn ? nil : question }
        }
        .buttonStyle(ChipStyle(isOn: isOn)).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func answer(_ answer: QuickAnswer) -> some View {
        VStack(alignment: .leading, spacing: z(12)) {
            Text(answer.words).font(.z(.title3)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let match = answer.match {
                MatchBanner(match: match, note: match.hasScore ? nil : match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .clipShape(.rect(cornerRadius: 10))
                Button("Show in timeline") { store.reveal(matchID: match.id) }.buttonStyle(.readableLink)
            }
        }
        // The old answer goes at once, or its words show through the new ones.
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
    }
}

struct ChipStyle: ButtonStyle {
    let isOn: Bool
    /// On the window's own colour rather than a card, where the usual shade wouldn't show.
    var isOnWindow = false

    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration, isOn: isOn, isOnWindow: isOnWindow) }

    private struct Chip: View {
        @State private var isHovering = false
        let configuration: Configuration
        let isOn: Bool
        let isOnWindow: Bool

        var body: some View {
            configuration.label.lineLimit(1)
                .foregroundStyle(isOn ? .white : isOnWindow ? Palette.link : .primary)
                .padding(.horizontal, z(12)).frame(height: z(28))
                .background(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(isOnWindow ? Palette.card : Palette.raised), in: .capsule)
                .overlay { if isOnWindow { Capsule().strokeBorder(.primary.opacity(0.14)) } }
                .overlay { Capsule().fill(.primary.opacity(configuration.isPressed ? 0.14 : isHovering ? 0.07 : 0)) }
                .contentShape(.capsule)
                .onHover { isHovering = $0 }
        }
    }
}

/// Lays views out like words, starting a new line when one is full.
struct Flow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let spots = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? spots.map(\.maxX).max() ?? 0, height: spots.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY), proposal: ProposedViewSize(spot.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
