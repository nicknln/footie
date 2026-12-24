import SwiftUI

/// The club's colour as a soft, still mesh.
struct ClubMesh: View {
    let team: Team

    var body: some View {
        let color = Club.color(team), dark = color.mix(with: .black, by: 0.55)
        MeshGradient(width: 3, height: 3,
                     points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.5, 0.5], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                     colors: [color, dark, color, dark, color, color, dark, color, dark])
    }
}

/// The top of a team's page: who they are, where they stand and when they next play.
struct ClubHero: View {
    @Environment(ScoreStore.self) private var store
    let team: Team
    let isNarrow: Bool

    var body: some View {
        HStack(spacing: z(isNarrow ? 16 : 22)) {
            CrestDisc(team: team, size: z(isNarrow ? 76 : 104)).shadow(color: .black.opacity(0.3), radius: 12, y: 5)
            VStack(alignment: .leading, spacing: z(3)) {
                Text(team.shortName).font(.system(size: z(isNarrow ? 32 : 44), weight: .heavy).width(.condensed))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(team.name).accessibilityAddTraits(.isHeader)
                if let place { Text(place).font(.z(isNarrow ? .body : .title3)).fixedSize(horizontal: false, vertical: true) }
                followButton.padding(.top, z(6))
            }
            Spacer(minLength: 0)
            if store.liveMatch(of: team.id) == nil, let next = store.nextMatch(of: team.id) { countdown(to: next) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, z(28))
        .frame(maxWidth: z(980)).frame(maxWidth: .infinity).frame(height: z(isNarrow ? 170 : 220))
        .background {
            ClubMesh(team: team)
                .overlay(alignment: .trailing) { Crest(team: team, size: z(400)).opacity(0.12).offset(x: z(60), y: z(30)) }
                .environment(\.colorScheme, .dark)
                .clipped()
        }
    }

    private var place: String? {
        guard let league = store.mainLeague(of: team.id) else { return nil }
        guard !store.hidesScores, let standing = store.standing(of: team.id, in: league) else { return league.name }
        return "\(standing.rank.ordinal) in the \(league.name), \(standing.points) points"
    }

    private var followButton: some View {
        let isFollowing = store.isFollowing(team)
        return FollowButton(team: team) { isFollowing in
            Label(isFollowing ? "Following" : "Follow", systemImage: isFollowing ? "star.fill" : "star").fontWeight(.medium)
                .padding(.horizontal, z(12)).frame(height: z(28)).background(.black.opacity(0.28), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFollowing ? "Unfollow \(team.name)" : "Follow \(team.name)")
        .accessibilityInputLabels(["Follow", "Following", "Unfollow"])
    }

    private func countdown(to match: Match) -> some View {
        VStack(alignment: .trailing, spacing: z(2)) {
            Text("Next match").font(.z(.callout))
            // Once a minute is enough, and it only runs while the page is open.
            SwiftUI.TimelineView(.everyMinute) { context in
                Text(Self.wait(until: match.kickoff, from: context.date))
                    .font(.system(size: z(isNarrow ? 22 : 30), weight: .bold).width(.condensed)).contentTransition(.numericText())
            }
            Text("\(match.opponent(of: team.id).shortName), \(match.kickoff.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                .font(.z(isNarrow ? .body : .title3)).lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    /// "In 2 days, 3 hours", or minutes on the day.
    static func wait(until kickoff: Date, from now: Date) -> String {
        let minutes = Int((kickoff.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes > 0 else { return "Starting now" }
        let days = minutes / 1440, hours = minutes % 1440 / 60
        func count(_ number: Int, _ unit: String) -> String { "\(number) \(unit)\(number == 1 ? "" : "s")" }
        let parts = days > 0 ? [count(days, "day"), hours > 0 ? count(hours, "hour") : nil]
            : hours > 0 ? [count(hours, "hour"), minutes % 60 > 0 ? "\(minutes % 60) min" : nil] : ["\(minutes) min"]
        return "In " + parts.compactMap { $0 }.joined(separator: ", ")
    }
}
