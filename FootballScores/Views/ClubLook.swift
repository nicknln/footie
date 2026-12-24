import SwiftUI

extension Font {
    /// Narrow, heavy figures like a scoreboard's, used for every score and kick-off time.
    @MainActor static func score(_ size: CGFloat) -> Font { .system(size: FootballScores.z(size), weight: .bold).width(.condensed) }
}

/// A crest on a white disc, so dark and colourful crests both show up on a club's colour.
struct CrestDisc: View {
    let team: Team
    let size: CGFloat
    var body: some View { Crest(team: team, size: size * 0.7).frame(width: size, height: size).background(.white, in: .circle)
        // Otherwise a banner's own settings ask for the crest meant for dark backgrounds, which can be all white.
        .environment(\.colorScheme, .light).environment(\.backgroundProminence, .standard) }
}

/// The two clubs' colours, meeting in the dark behind the score.
struct ClubGradient: View {
    let match: Match

    var body: some View {
        let middle = Color(white: 0.09)
        LinearGradient(stops: [.init(color: Club.color(match.home), location: 0.36), .init(color: middle, location: 0.44),
                               .init(color: middle, location: 0.56), .init(color: Club.color(match.away), location: 0.64)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

extension Color {
    /// The live minute on a club's banner, which is dark in both light and dark mode.
    static let liveOnDark = Color(red: 0.3, green: 0.88, blue: 0.45)
}

/// Two clubs side by side in their own colours, with the time or score between them.
struct MatchBanner: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let match: Match
    var note: String?
    var opensTeams = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            banner(isCompact: false).frame(minWidth: z(440))
            banner(isCompact: true)
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                ClubGradient(match: match)
                // The scorers' colour sweeps across from their side.
                if let goal {
                    Club.color(goal.team).transition(reduceMotion ? .opacity : .move(edge: goal.team.id == match.home.id ? .leading : .trailing))
                }
            }
            .clipped()
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.2), value: goal)
        .accessibilityElement(children: .contain)
    }

    private var goal: ScoreStore.Celebration? { store.celebration(in: match) }

    /// Without much width, each name goes under its crest rather than beside it.
    private func banner(isCompact: Bool) -> some View {
        HStack(spacing: z(isCompact ? 4 : 12)) {
            side(match.home, isHome: true, isCompact: isCompact)
            middle
                .frame(width: z(isCompact ? 88 : 128))
                .accessibilityElement()
                .accessibilityAddTraits([.isStaticText, .isHeader])
                .accessibilityLabel(store.spoken(match))
                .accessibilitySortPriority(1)
            side(match.away, isHome: false, isCompact: isCompact)
        }
        .padding(.horizontal, z(isCompact ? 8 : 14)).frame(height: z(goal != nil ? 140 : isCompact ? 100 : 84))
    }

    private var middle: some View {
        VStack(spacing: 0) {
            if goal != nil { Text("GOAL!").font(.score(22)).kerning(2).lineLimit(1).transition(.scale.combined(with: .opacity)) }
            if store.hides(match) {
                Image(systemName: "eye.slash").font(.z(.title2))
            } else {
                Text(match.hasScore ? "\(match.homeScore)–\(match.awayScore)" : match.statusText)
                    .font(.score(34)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
                    .modifier(JumpingScore(goal: goal))
            }
            if goal != nil {
                EmptyView()
            } else if match.hasScore {
                Text(match.statusText == "FT" ? "Full time" : match.statusText)
                    .font(.z(match.isLive ? .title3 : .callout)).fontWeight(.semibold)
                    .foregroundStyle(match.isLive ? Color.liveOnDark : .white)
            } else if let note {
                Text(note).font(.z(.callout)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    @ViewBuilder private func side(_ team: Team, isHome: Bool, isCompact: Bool) -> some View {
        let layout = isCompact ? AnyLayout(VStackLayout(spacing: z(4))) : AnyLayout(HStackLayout(spacing: z(10)))
        let content = layout {
            if isHome || isCompact { CrestDisc(team: team, size: z(isCompact ? 40 : 48)) }
            VStack(alignment: isCompact ? .center : isHome ? .leading : .trailing, spacing: z(1)) {
                HStack(spacing: z(4)) {
                    Text(team.shortName).font(.z(isCompact ? .callout : .title3)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
                    YourStar(team: team).font(.z(.caption)).foregroundStyle(.yellow)
                }
                HStack(spacing: z(5)) {
                    SideLabel(team: team, match: match)
                    if note == nil, !store.hidesScores, let standing = store.standing(of: team.id, in: match.league) {
                        Text(standing.rank.ordinal).font(.z(.callout))
                    }
                }
            }
            if !isHome, !isCompact { CrestDisc(team: team, size: z(48)) }
        }
        .frame(maxWidth: .infinity, alignment: isCompact ? .center : isHome ? .leading : .trailing).contentShape(.rect)
        .opacity(goal == nil || goal?.team.id == team.id ? 1 : 0.4)
        .scaleEffect(goal?.team.id == team.id && !reduceMotion ? 1.12 : 1, anchor: isCompact ? .center : isHome ? .leading : .trailing)
        if opensTeams {
            Button { store.open(team) } label: { content }.buttonStyle(.plain)
                .accessibilityLabel(team.name).accessibilityHint("Opens the team's page")
        } else {
            content.accessibilityHidden(true)
        }
    }
}
