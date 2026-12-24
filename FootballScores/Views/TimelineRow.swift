import SwiftUI

/// One match in the timeline, as a card of its own. Clicking it opens it into a larger one.
struct TimelineRow: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var place = Place()
    let match: Match
    /// Shows details below the match instead of in a large card, for pages without room for one.
    var opensInPlace = false
    static let scoreWidth: CGFloat = 80
    /// A match's height when closed: its score and the space around it.
    static let closedHeight: CGFloat = 46 + 3 * 2

    /// Where the row is. Kept out of SwiftUI's sight, so that scrolling doesn't redraw it.
    private final class Place { var frame = CGRect.zero }

    var body: some View {
        let isOpen = store.isOpen(match)
        VStack(spacing: 0) {
            Button(action: open) {
                if isProminent { MatchBanner(match: match) } else { summary }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.spoken(match))
            .accessibilityInputLabels([match.home.shortName, match.away.shortName])
            .accessibilityHint(isOpen ? "Hides details" : "Shows details")
            if isOpen {
                Group {
                    if store.hides(match) { WatchVerdict(match: match) } else { MatchDetails(match: match, showsTeamLinks: !opensInPlace) }
                }
                .padding(.horizontal, z(12)).padding(.top, z(8)).padding(.bottom, z(12))
            }
        }
        .background(Palette.card)
        .clipShape(.rect(cornerRadius: 10))
        .background {
            if isHovering { RoundedRectangle(cornerRadius: 10).fill(Palette.card).shadow(color: .black.opacity(0.25), radius: 9, y: 4) }
        }
        .scaleEffect(isHovering && !reduceMotion ? 1.015 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [place] in place.frame = $0 }
        .celebrates(match)
        .padding(.vertical, z(3))
        .padding(.horizontal, z(8))
        .onHover { hovering in withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { isHovering = hovering } }
        .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] row, phase in
            row.opacity(phase.isIdentity || reduceMotion ? 1 : 0.4).scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
        }
    }

    /// A followed team's match shows its details in the list from kick-off, so it closes there too.
    private func open() {
        if opensInPlace || store.isOpen(match) || store.startsOpen(match) {
            withAnimation(reduceMotion ? nil : .snappy) { store.toggleOpen(match) }
        } else {
            store.expand(match, from: place.frame)
        }
    }

    /// A followed team's live match is the most important thing on screen.
    private var isProminent: Bool { match.isLive && isYours }
    private var isYours: Bool { store.isYours(match) }

    private var summary: some View {
        let quiet = isYours ? Color.white : Palette.secondaryText
        return HStack(spacing: z(10)) {
            name(match.home, alignment: .trailing)
            crest(match.home)
            VStack(spacing: 0) {
                if store.hides(match) {
                    Image(systemName: "eye.slash").foregroundStyle(quiet).accessibilityLabel("Score hidden").font(.z(.title3))
                } else if match.hasScore {
                    Text("\(match.homeScore)–\(match.awayScore)").font(.score(20)).monospacedDigit()
                        .contentTransition(.numericText())
                    StatusLabel(match: match).font(.z(match.isLive ? .callout : .caption))
                } else if case .disrupted(let label) = match.phase {
                    Text(label).font(.z(.callout)).foregroundStyle(quiet).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text(match.statusText).font(.z(.body)).foregroundStyle(quiet).monospacedDigit()
                }
            }
            .frame(width: z(Self.scoreWidth), height: z(36))
            crest(match.away)
            name(match.away, alignment: .leading)
        }
        .padding(.horizontal, z(12))
        // One height for every row keeps scrolling steady.
        .frame(height: z(46))
        .background { if isYours { ClubGradient(match: match) } else if isHovering { edges } }
        .modifier(OnClubColour(isOn: isYours))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// The clubs' colours at either end, under the pointer.
    private var edges: some View {
        LinearGradient(stops: [.init(color: Club.color(match.home).opacity(0.45), location: 0), .init(color: .clear, location: 0.22),
                               .init(color: .clear, location: 0.78), .init(color: Club.color(match.away).opacity(0.45), location: 1)],
                       startPoint: .leading, endPoint: .trailing)
            .transition(.opacity)
    }

    @ViewBuilder private func crest(_ team: Team) -> some View {
        if isYours { CrestDisc(team: team, size: z(30)) } else { Crest(team: team, size: z(24)).frame(width: z(30)) }
    }

    private func name(_ team: Team, alignment: Alignment) -> some View {
        let title = HStack(spacing: z(5)) {
            if store.isFollowing(team) {
                Image(systemName: "star.fill").font(.z(.caption2)).foregroundStyle(Palette.star)
                    .accessibilityLabel("Following")
            }
            Text(team.shortName).fontWeight(.medium).lineLimit(1)
        }
        return VStack(alignment: alignment.horizontal, spacing: z(1)) {
            title
            SideLabel(team: team, match: match, showsBoth: store.isOpen(match))
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }
}

/// White text and the light versions of colours, for content on a club's colour.
private struct OnClubColour: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.foregroundStyle(.white).environment(\.colorScheme, .dark).environment(\.backgroundProminence, .increased)
        } else {
            content
        }
    }
}

/// Goals and cards, or how the sides compare before kick-off, with buttons to follow each team.
struct MatchDetails: View {
    @Environment(ScoreStore.self) private var store
    let match: Match
    var showsTeamLinks = true
    var isLarge = false

    var body: some View {
        VStack(spacing: z(isLarge ? 12 : 8)) {
            if match.isFinished { Recap(match: match) }
            if let shootout = match.shootout { Text(shootout) }
            ForEach(match.events) { EventLine(match: match, event: $0, gap: TimelineRow.scoreWidth) }
            if match.phase == .scheduled {
                MatchComparison(match: match, labelWidth: isLarge ? 110 : TimelineRow.scoreWidth).padding(.vertical, z(4))
            } else if match.events.isEmpty {
                Text(emptyText).foregroundStyle(Palette.secondaryText)
            }
            if isLarge { facts } else if let venue = match.venue { Text(venue).foregroundStyle(Palette.secondaryText) }
            HStack {
                followButton(match.home)
                followButton(match.away)
            }
            .padding(.top, z(4))
            if !match.isFinished, store.isYours(match) { muteButton }
            if showsTeamLinks {
                HStack(spacing: z(16)) {
                    TeamLink(team: match.home)
                    TeamLink(team: match.away)
                }
            }
        }
        .font(.z(isLarge ? .body : .callout))
    }

    private var facts: some View {
        VStack(spacing: z(12)) {
            Divider()
            HStack(alignment: .top, spacing: z(8)) {
                fact("Kick-off", "\(match.kickoff.formatted(.dateTime.weekday(.wide))) at \(match.kickoff.formatted(date: .omitted, time: .shortened))",
                     spoken: match.kickoff.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())) { DateTile(date: match.kickoff) }
                fact("Ground", match.venue ?? "To be confirmed") { PitchTile() }
                fact("Competition", match.league.name) { Crest(team: match.league.badge, size: z(34)) }
            }
            Divider()
        }
        .padding(.top, z(4))
    }

    private func fact(_ title: String, _ value: String, spoken: String? = nil, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: z(3)) {
            // The same height for each, so the text below lines up.
            icon().frame(height: z(36)).padding(.bottom, z(2)).accessibilityHidden(true)
            Text(title).font(.z(.callout)).foregroundStyle(Palette.secondaryText)
            Text(value).fontWeight(.medium).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(spoken ?? value)")
    }

    private var emptyText: String {
        switch match.phase {
        case .scheduled, .live: "No goals or cards yet."
        case .finished: "No goals or cards."
        case .disrupted: "This match isn't going ahead as scheduled."
        }
    }

    private var muteButton: some View {
        let isMuted = store.isMuted(match)
        return Button(isMuted ? "Alerts Muted" : "Mute Alerts", systemImage: isMuted ? "bell.slash.fill" : "bell") { store.setMuted(match.id, !isMuted) }
            .controlSize(.small)
            .help(isMuted ? "Turn this match's notifications back on" : "Turn off notifications for this match only")
            .accessibilityLabel(isMuted ? "Unmute alerts for this match" : "Mute alerts for this match")
    }

    private func followButton(_ team: Team) -> some View {
        let isFollowing = store.isFollowing(team)
        return FollowButton(team: team) { isFollowing in
            Label(isFollowing ? "Following \(team.shortName)" : "Follow \(team.shortName)", systemImage: isFollowing ? "star.fill" : "star")
        }
        .controlSize(.small)
        .accessibilityLabel(isFollowing ? "Unfollow \(team.name)" : "Follow \(team.name)")
        .accessibilityInputLabels(["Follow \(team.shortName)", "Following \(team.shortName)", "Unfollow \(team.shortName)"])
    }
}

/// A goal or card, on its team's side of the score.
struct EventLine: View {
    let match: Match
    let event: MatchEvent
    let gap: CGFloat
    private var isHome: Bool { event.teamID == match.home.id }

    var body: some View {
        HStack(spacing: z(gap)) {
            half(isHome, alignment: .trailing)
            half(!isHome, alignment: .leading)
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(match.spoken(event))
    }

    @ViewBuilder private func half(_ isShown: Bool, alignment: Alignment) -> some View {
        if isShown {
            HStack(spacing: z(8)) {
                if !isHome { icon }
                // In a narrow window the name is cut short, never the minute.
                HStack(spacing: z(4)) {
                    Text(event.player ?? title).lineLimit(1)
                    Text(detail).fixedSize()
                }
                if isHome { icon }
            }
            .frame(maxWidth: .infinity, alignment: alignment)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: z(1))
        }
    }

    var detail: String {
        let note: String? = switch event.kind {
        case .penalty: "(pen)"
        case .ownGoal: "(own goal)"
        // The cards differ only in colour, so they are also named where the Mac is set to do so.
        case .yellowCard where namesCards: "(yellow)"
        case .redCard where namesCards: "(red)"
        default: nil
        }
        return [note, event.minute].compactMap { $0 }.joined(separator: " ")
    }

    private var namesCards: Bool { NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor }

    var title: String {
        switch event.kind {
        case .goal, .penalty, .ownGoal: "Goal"
        case .yellowCard: "Yellow card"
        case .redCard: "Red card"
        }
    }

    var icon: some View {
        Group {
            switch event.kind {
            case .goal, .penalty, .ownGoal: Image(systemName: "soccerball")
            case .yellowCard: CardIcon(color: .yellow)
            case .redCard: CardIcon(color: .red)
            }
        }
        .frame(width: z(18))
        .help(title)
        .accessibilityLabel(title)
    }
}
