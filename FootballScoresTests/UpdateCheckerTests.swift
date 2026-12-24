import Foundation
import Testing
@testable import FootballScores

@MainActor
struct UpdateCheckerTests {
    private func result(_ reply: String, current: String = "1.9") async -> UpdateChecker.Result? {
        let checker = UpdateChecker { guard let latest = PublishedVersion(Data(reply.utf8)) else { throw URLError(.badServerResponse) }; return latest }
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
            let checker = UpdateChecker { guard let latest = PublishedVersion(Data(reply.utf8)) else { throw URLError(.badServerResponse) }; return latest }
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
        #expect(await result(#"{"message":"Not Found"}"#) == .checkFailed)
        #expect(await result(#"{"tag_name":"nightly"}"#) == .checkFailed)
        let offline = UpdateChecker { throw URLError(.notConnectedToInternet) }
        await offline.check()
        #expect(offline.result == .checkFailed)
    }

    @Test func onlyTrustsPackagesFromTheReleasePage() throws {
        func package(_ url: String, _ digest: String = #""sha256:abc""#, name: String = "a.pkg") -> PublishedVersion.Package? {
            PublishedVersion(Data(#"{"tag_name":"v2.0","assets":[{"name":"\#(name)","digest":\#(digest),"browser_download_url":"\#(url)"}]}"#.utf8))?.package
        }
        let good = UpdateSource.downloads + "v2.0/a.pkg"
        #expect(package(good) == .init(url: try #require(URL(string: good)), sha256: "abc"))
        #expect(package("https://example.com/a.pkg") == nil)
        #expect(package(good, "null") == nil)
        #expect(package(good, name: "notes.txt") == nil)
    }
}
