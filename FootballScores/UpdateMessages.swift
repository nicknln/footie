import Foundation

/// What the app and its updater share: where new versions are published, and how they talk.
enum UpdateSource {
    static let service = "local.FootballScores.Updater"
    /// A small file attached to every release by Scripts/make-pkg.sh. It's an ordinary download, because
    /// GitHub's API only allows 60 requests an hour from each internet connection.
    static let feed = URL(string: "https://github.com/nicknln/footie/releases/latest/download/latest.json")!
    static let downloads = "https://github.com/nicknln/footie/releases/download/"

    static func latest() async throws -> PublishedVersion {
        let request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let latest = PublishedVersion(data) else { throw URLError(.badServerResponse) }
        return latest
    }

    /// What to tell the user when the check fails, blaming their connection only if that's the cause.
    static func explain(_ error: any Error) -> String {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut:
            "GitHub couldn't be reached. Check your connection, then try again."
        default: "GitHub isn't answering properly at the moment. Try again later."
        }
    }
}

/// The newest version on GitHub.
struct PublishedVersion: Equatable, Sendable {
    struct Package: Equatable, Sendable {
        let url: URL
        let sha256: String
    }
    let version: String
    /// What's new, in a sentence.
    let summary: String?
    let package: Package?

    init?(_ data: Data) {
        struct Reply: Decodable { let version: String, summary: String?, package: URL?, sha256: String? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.version.first?.isNumber == true else { return nil }
        version = reply.version
        summary = reply.summary
        if let url = reply.package, let sha256 = reply.sha256, url.pathExtension == "pkg", url.absoluteString.hasPrefix(UpdateSource.downloads) {
            package = Package(url: url, sha256: sha256)
        } else { package = nil }
    }

    /// Compares numbers, so 1.10 is newer than 1.9.
    static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }
}

/// The two steps of an update. They take no details, so nothing can make the updater install anything else.
enum InstallRequest: Codable, Sendable {
    /// Download the latest version and check it. This can be cancelled.
    case prepare
    /// Swap it in and open it.
    case finish
}

struct InstallReply: Codable, Sendable {
    /// Why the step failed, or nil if it worked.
    var problem: String?
}
