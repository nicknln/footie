import Foundation
import Testing
@testable import FootballScores

@MainActor
struct UpdateCheckerTests {
    private func checker(_ reply: String) -> UpdateChecker {
        UpdateChecker { guard let latest = PublishedVersion(Data(reply.utf8)) else { throw URLError(.badServerResponse) }; return latest }
    }

    private func result(_ reply: String) async -> UpdateChecker.Result? {
        let checker = checker(reply)
        await checker.check(current: "1.9")
        #expect(!checker.isChecking)
        return checker.result
    }

    @Test func comparesTheLatestVersion() async {
        #expect(await result(#"{"version":"1.10"}"#) == .available("1.10"))
        #expect(await result(#"{"version":"1.9"}"#) == .upToDate)
        #expect(await result(#"{"version":"1.8"}"#) == .upToDate)
    }

    @Test func quietChecksOnlyShowTheCard() async {
        let new = checker(#"{"version":"1.10","summary":"Faster."}"#)
        await new.checkQuietly(current: "1.9")
        #expect(new.card?.version == "1.10" && new.card?.summary == "Faster.")
        #expect(new.result == nil)
        // With the sidebar hidden, there's no card to see.
        await new.checkQuietly(current: "1.9", showsAlert: true)
        #expect(new.result == .available("1.10"))
        for reply in [#"{"version":"1.9"}"#, #"{"message":"Not Found"}"#] {
            let quiet = checker(reply)
            await quiet.checkQuietly(current: "1.9", showsAlert: true)
            #expect(quiet.card == nil && quiet.result == nil)
        }
    }

    @Test func closedCardStaysClosedUntilANewerVersion() async {
        let replies = [#"{"version":"2.0"}"#, #"{"version":"2.0"}"#, #"{"version":"2.1"}"#].compactMap { PublishedVersion(Data($0.utf8)) }
        var next = 0
        let checker = UpdateChecker { await MainActor.run { defer { next += 1 }; return replies[next] } }
        await checker.checkQuietly(current: "1.9")
        checker.closeCard()
        #expect(checker.card == nil)
        await checker.checkQuietly(current: "1.9")
        #expect(checker.card == nil)
        await checker.checkQuietly(current: "1.9")
        #expect(checker.card?.version == "2.1")
    }

    @Test func onlyBlamesTheConnectionWhenItIsTheConnection() async throws {
        func message(_ code: URLError.Code) async -> String? {
            let checker = UpdateChecker { throw URLError(code) }
            await checker.check()
            return checker.result?.message
        }
        #expect(try #require(await message(.notConnectedToInternet)).contains("connection"))
        #expect(try #require(await message(.badServerResponse)).contains("connection") == false)
    }

    @Test func onlyTrustsPackagesFromTheReleasePage() throws {
        func package(_ url: String, _ sha256: String? = "abc") -> PublishedVersion.Package? {
            PublishedVersion(Data("{\"version\":\"2.0\",\"package\":\"\(url)\"\(sha256.map { ",\"sha256\":\"\($0)\"" } ?? "")}".utf8))?.package
        }
        let good = UpdateSource.downloads + "v2.0/a.pkg"
        #expect(package(good) == .init(url: try #require(URL(string: good)), sha256: "abc"))
        #expect(package("https://example.com/a.pkg") == nil)
        #expect(package(good, nil) == nil)
        #expect(package(UpdateSource.downloads + "v2.0/notes.txt") == nil)
    }
}
