import SwiftUI

/// The match opened from the timeline, over the top of it.
struct ExpandedMatchLayer: View {
    @Environment(ScoreStore.self) private var store

    var body: some View {
        if let expansion = store.expansion {
            ExpandedMatch(match: store.match(expansion.match.id) ?? expansion.match, origin: expansion.origin).id(expansion.match.id)
        }
    }
}

/// A large card that grows out of a match's row, and shrinks back into it when closed.
private struct ExpandedMatch: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isFocused: Bool
    @State private var isGrown = false
    @State private var contentHeight: CGFloat = 0
    let match: Match
    let origin: CGRect?

    var body: some View {
        GeometryReader { geometry in
            let frame = isGrown ? grownFrame(in: geometry.size) : startFrame(in: geometry.size)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.ultraThinMaterial).opacity(isGrown ? 1 : 0)
                    .contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
                card(width: grownFrame(in: geometry.size).width)
                    .frame(width: frame.width, height: frame.height, alignment: .top)
                    .background(Palette.card)
                    .clipShape(.rect(cornerRadius: isGrown ? 20 : 10))
                    .shadow(color: .black.opacity(isGrown ? 0.25 : 0), radius: 24, y: 10)
                    .offset(x: frame.minX, y: frame.minY)
                    .opacity(isGrown ? 1 : 0)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private func startFrame(in size: CGSize) -> CGRect {
        if let origin, !reduceMotion { return origin }
        // Without a row to grow from, it only fades in.
        return grownFrame(in: size)
    }

    private func grownFrame(in size: CGSize) -> CGRect {
        let width = min(size.width - z(32), z(680)), height = min(contentHeight, size.height - z(32))
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func card(width: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                VStack(spacing: z(16)) {
                    if store.hides(match) { WatchVerdict(match: match) } else { MatchDetails(match: match, isLarge: true) }
                }
                .padding(z(20))
            }
            .frame(width: width)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                // Its full size is known only once it has been laid out.
                if contentHeight == 0 {
                    contentHeight = height
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.45, bounce: 0.16)) { isGrown = true }
                    isFocused = true
                } else {
                    withAnimation(reduceMotion ? nil : .snappy) { contentHeight = height }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // A scroll bar that always shows would keep the header from reaching the edge.
        .scrollIndicators(.never)
        .overlay(alignment: .topTrailing) {
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
                .keyboardShortcut(.cancelAction).help("Close").padding(z(12))
        }
    }

    private func close() {
        withAnimation(reduceMotion ? .easeIn(duration: 0.12) : .spring(duration: 0.35, bounce: 0)) {
            isGrown = false
        } completion: {
            if store.expansion?.match.id == match.id { store.closeExpansion() }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            side(match.home)
            VStack(spacing: z(2)) {
                if store.hides(match) {
                    Image(systemName: "eye.slash").font(.z(.largeTitle))
                } else if case .disrupted(let label) = match.phase {
                    Text(label).font(.z(.title2)).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.center)
                } else {
                    Text(match.hasScore ? "\(match.homeScore)–\(match.awayScore)" : match.statusText)
                        .font(.score(50)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.5)
                    if match.hasScore {
                        Text(match.statusText == "FT" ? "Full time" : match.statusText).font(.z(.title3)).fontWeight(.semibold)
                            .foregroundStyle(match.isLive ? Color.liveOnDark : .white)
                    }
                }
            }
            .frame(width: z(150))
            side(match.away)
        }
        .foregroundStyle(.white)
        .frame(height: z(170))
        .background(ClubGradient(match: match))
        .accessibilityElement().accessibilityAddTraits([.isStaticText, .isHeader]).accessibilityLabel(store.spoken(match))
        .accessibilityFocused($isFocused)
    }

    private func side(_ team: Team) -> some View {
        VStack(spacing: z(8)) {
            CrestDisc(team: team, size: z(76))
            HStack(spacing: z(4)) {
                Text(team.shortName).font(.z(.title2)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.6)
                if store.isFollowing(team) { Image(systemName: "star.fill").font(.z(.callout)).foregroundStyle(.yellow) }
            }
            SideLabel(team: team, match: match, showsBoth: true).padding(.top, z(-5))
        }
        .padding(.horizontal, z(8)).frame(maxWidth: .infinity)
    }
}
