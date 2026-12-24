import Foundation
import Testing
@testable import FootballScores

@MainActor
struct SavedTextTests {
    /// The AI isn't used for these: an unsaved text falls back to the plain words, as the brief has no instructions.
    private func brief(_ facts: String) -> Brief { Brief(instructions: "", facts: facts, plain: "Plain.") }

    @Test func aSavedSummaryIsReusedOnlyForTheSameResults() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        defaults.set(["key": "week1", "facts": "2-1", "words": "Saved.", "isAI": true], forKey: "written-summary")

        let same = AppleAI(defaults: defaults)
        await same.write("week1", brief("2-1"), savedAs: "summary")
        #expect(same.texts["week1"] == AppleAI.Text(words: "Saved.", isAI: true))

        for (key, facts) in [("week2", "2-1"), ("week1", "3-1")] {
            let changed = AppleAI(defaults: defaults)
            await changed.write(key, brief(facts), savedAs: "summary")
            #expect(changed.texts[key]?.words == "Plain.")
            defaults.set(["key": "week1", "facts": "2-1", "words": "Saved.", "isAI": true], forKey: "written-summary")
        }
    }
}
