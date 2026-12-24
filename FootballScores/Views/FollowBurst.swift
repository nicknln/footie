import SwiftUI

/// Follows or unfollows a team. Following one throws its crest and colours out of the button.
struct FollowButton<Label: View>: View {
    @Environment(ScoreStore.self) private var store
    @Environment(Notifier.self) private var notifier
    @Environment(FollowBurst.self) private var burst: FollowBurst?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the burst comes from. Kept in a class, so scrolling doesn't redraw the button.
    @State private var place = Place()
    let team: Team
    /// The welcome asks about notifications in a step of its own.
    var asksPermission = true
    var animation: Animation?
    /// Where the star is in the button.
    var star = HorizontalAlignment.leading
    @ViewBuilder let label: (_ isFollowing: Bool) -> Label

    private final class Place { var frame = CGRect.zero }

    private var starPosition: CGPoint {
        let frame = place.frame, inset = min(frame.width / 2, 22)
        let x = star == .leading ? frame.minX + inset : star == .trailing ? frame.maxX - inset : frame.midX
        return CGPoint(x: x, y: frame.midY)
    }

    var body: some View {
        let isFollowing = store.isFollowing(team)
        Button {
            withAnimation(reduceMotion ? nil : animation) { store.toggleFollow(team) }
            guard !isFollowing else { return }
            if asksPermission { notifier.requestPermission() }
            if !reduceMotion { burst?.play(team, from: starPosition) }
        } label: { label(isFollowing) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }
    }
}

/// The bursts playing in one window, sheet or popover.
@MainActor @Observable final class FollowBurst {
    struct Shot: Identifiable {
        let id = UUID()
        let team: Team
        let origin: CGPoint
        let start = Date.now
    }
    static let duration = 1.6
    private(set) var shots: [Shot] = []

    func play(_ team: Team, from origin: CGPoint) {
        let shot = Shot(team: team, origin: origin)
        shots.append(shot)
        Task {
            try? await Task.sleep(for: .seconds(Self.duration))
            shots.removeAll { $0.id == shot.id }
        }
    }
}

extension View {
    /// Draws bursts over this view for the follow buttons inside it.
    func showsFollowBursts() -> some View { modifier(FollowBurstLayer()) }
}

private struct FollowBurstLayer: ViewModifier {
    @State private var burst = FollowBurst()

    func body(content: Content) -> some View {
        content
            .environment(burst)
            .overlay {
                GeometryReader { geometry in
                    let corner = geometry.frame(in: .global).origin
                    ForEach(burst.shots) { shot in
                        ClubBurst(team: shot.team, start: shot.start, origin: CGPoint(x: shot.origin.x - corner.x, y: shot.origin.y - corner.y))
                    }
                }
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}

/// The club's crest, footballs and paper in its colours. It exists only while it plays.
private struct ClubBurst: View {
    private enum Piece { case crest, ball }
    let team: Team
    let start: Date
    let origin: CGPoint

    var body: some View {
        SwiftUI.TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { canvas, _ in
                // The same seed every frame keeps each piece on its own path.
                var random = SeededRandom(state: 23)
                drawPaper(in: canvas, at: time, using: &random)
                drawPieces(in: canvas, at: time, using: &random)
            } symbols: {
                Crest(team: team, size: 60).tag(Piece.crest)
                ZStack {
                    Circle().fill(.white).padding(3)
                    Image(systemName: "soccerball").resizable().scaledToFit().foregroundStyle(Color(white: 0.12))
                }
                .frame(width: 60, height: 60).tag(Piece.ball)
            }
        }
    }

    private func drawPaper(in canvas: GraphicsContext, at time: Double, using random: inout SeededRandom) {
        let club = Club.color(team), colors = [club, Color(white: 0.96), club.opacity(0.65), .yellow]
        let reach = (1 - exp(-3 * time)) * 0.57
        for index in 0..<44 {
            let angle = Double.random(in: 0...(2 * .pi), using: &random), speed = Double.random(in: 90...290, using: &random)
            let width = Double.random(in: 5...9, using: &random), spin = Double.random(in: -8...8, using: &random) * time
            let height = width * 2 * (0.3 + 0.7 * abs(cos(spin)))
            var piece = canvas
            piece.opacity = max(0, min(1, (1.5 - time) / 0.45))
            piece.translateBy(x: origin.x + cos(angle) * speed * reach, y: origin.y + sin(angle) * speed * reach + 70 * time * time)
            piece.rotate(by: .radians(spin))
            piece.fill(Path(roundedRect: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), cornerRadius: 1.5),
                       with: .color(colors[index % colors.count]))
        }
    }

    private func drawPieces(in canvas: GraphicsContext, at time: Double, using random: inout SeededRandom) {
        for index in 0..<9 {
            let isCrest = index.isMultiple(of: 2), angle = Double(index) / 9 * 2 * .pi + 0.35
            let reach = Double.random(in: 80...140, using: &random), size = Double.random(in: isCrest ? 26...46 : 15...24, using: &random)
            let age = time - Double.random(in: 0...0.1, using: &random)
            guard age > 0, age < 1.4, let symbol = canvas.resolveSymbol(id: isCrest ? Piece.crest : .ball) else { continue }
            let out = 1 - pow(1 - min(1, age / 0.85), 3), scale = size / 60 * min(1, age / 0.18)
            var piece = canvas
            piece.opacity = min(1, (1.4 - age) / 0.4)
            piece.translateBy(x: origin.x + cos(angle) * reach * out, y: origin.y + sin(angle) * reach * out + 36 * age * age)
            piece.rotate(by: .radians(isCrest ? 0.35 * sin(age * 5 + angle) : 4 * out))
            piece.scaleBy(x: scale, y: scale)
            piece.draw(symbol, at: .zero)
        }
    }
}
