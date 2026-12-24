import Foundation
import Testing
@testable import FootballScores

@MainActor
struct UpdateCheckerTests {
    private func result(_ reply: String, current: String = "1.9") async -> UpdateChecker.Result? {
        let checker = UpdateChecker { Data(reply.utf8) }
        await checker.check(current: current)
        #expect(!checker.isChecking)
        return checker.result
    }

    @Test func comparesTheLatestVersion() async {
        #expect(await result(#"{"tag_name":"v1.10"}"#) == .available("1.10"))
        #expect(await result(#"{"tag_name":"1.9"}"#) == .upToDate)
        #expect(await result(#"{"tag_name":"v1.8"}"#) == .upToDate)
    }

    @Test func launchCheckOnlySpeaksUpForAnUpdate() async {
        func quiet(_ reply: String) async -> UpdateChecker.Result? {
            let checker = UpdateChecker { Data(reply.utf8) }
            await checker.checkQuietly(current: "1.9")
            return checker.result
        }
        #expect(await quiet(#"{"tag_name":"v1.10"}"#) == .available("1.10"))
        #expect(await quiet(#"{"tag_name":"v1.9"}"#) == nil)
        #expect(await quiet(#"{"message":"Not Found"}"#) == nil)
        let offline = UpdateChecker { throw URLError(.notConnectedToInternet) }
        await offline.checkQuietly()
        #expect(offline.result == nil)
    }

    @Test func saysWhenItCannotTell() async {
        #expect(await result(#"{"message":"Not Found"}"#) == .failed)
        #expect(await result(#"{"tag_name":"nightly"}"#) == .failed)
        let offline = UpdateChecker { throw URLError(.notConnectedToInternet) }
        await offline.check()
        #expect(offline.result == .failed)
    }
}
