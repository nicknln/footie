import SwiftUI
import Testing
@testable import FootballScores

/// Days that aren't drawn yet hold their place with a worked-out height. If it were wrong, the
/// timeline would drift away from "now" as they are drawn.
@MainActor
struct TimelineHeightTests {
    @Test func undrawnDaysAreExactlyAsTallAsDrawnOnes() async throws {
        let store = ScoreStore(provider: SampleScoreProvider(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.refreshAll()
        let timeline = store.timeline(followingOnly: false)
        let past = timeline.past.flatMap(\.matches), future = timeline.future.flatMap(\.matches)
        #expect(Set(past.map(\.league)).count == 2)
        for matches in [past, future, past + future] {
            let view = NSHostingView(rootView: VStack(spacing: 0) { MatchGroups(matches: matches) }
                .frame(width: 600).environment(store).environment(Notifier()))
            #expect(abs(view.fittingSize.height - MatchGroups.closedHeight(of: matches)) < 0.51)
        }
    }
}
