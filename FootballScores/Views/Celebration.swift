import SwiftUI

extension View {
    /// Throws confetti over a match when a followed team scores in it.
    func celebrates(_ match: Match) -> some View { modifier(Celebrating(match: match)) }
}

private struct Celebrating: ViewModifier {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let match: Match

    func body(content: Content) -> some View {
        let goal = store.celebration(in: match)
        content
            .overlay(alignment: .top) {
                if let goal, !reduceMotion {
                    Confetti(start: goal.start, color: Club.color(goal.team)).frame(height: z(360))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .zIndex(goal == nil ? 0 : 1)
    }
}

extension ScoreStore {
    func celebration(in match: Match) -> Celebration? { celebration?.match == match.id ? celebration : nil }
}

/// Paper in the club's colours. It exists only while it falls, so it costs nothing the rest of the time.
private struct Confetti: View {
    let start: Date
    let color: Color

    var body: some View {
        SwiftUI.TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                // The same seed every frame keeps each piece on its own path.
                var random = SeededRandom(state: 7)
                for index in 0..<110 {
                    let angle = Double.random(in: -2.6 ... -0.5, using: &random), speed = Double.random(in: 180...620, using: &random)
                    let spin = Double.random(in: -9...9, using: &random), width = Double.random(in: 5...10, using: &random)
                    var piece = canvas
                    piece.translateBy(x: size.width / 2 + cos(angle) * speed * time,
                                      y: size.height / 4 + sin(angle) * speed * time + 420 * time * time)
                    piece.rotate(by: .radians(spin * time))
                    piece.opacity = max(0, min(1, 2.2 - time))
                    let height = width * abs(cos(spin * time)) * 0.7 + 1
                    piece.fill(Path(CGRect(x: -width / 2, y: -height / 2, width: width, height: height)),
                               with: .color([color, .white, .yellow][index % 3]))
                }
            }
        }
    }
}

/// Repeats the same numbers, so an animation can redraw each piece in its place.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// A score that jumps when a followed team scores.
struct JumpingScore: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let goal: ScoreStore.Celebration?
    private struct Pose { var scale = 1.0; var tilt = 0.0 }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Pose(), trigger: reduceMotion ? nil : goal?.start) { view, pose in
            view.scaleEffect(pose.scale).rotationEffect(.degrees(pose.tilt))
        } keyframes: { _ in
            // The trigger also changes when the celebration ends, which shouldn't jump again.
            let size = goal == nil ? 1 : 1.6, tilt = goal == nil ? 0.0 : 5
            KeyframeTrack(\.scale) { SpringKeyframe(size, duration: 0.28); SpringKeyframe(1, duration: 0.7, spring: .bouncy) }
            KeyframeTrack(\.tilt) { LinearKeyframe(-tilt, duration: 0.12); LinearKeyframe(tilt, duration: 0.12); SpringKeyframe(0, duration: 0.5) }
        }
    }
}
