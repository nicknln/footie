import Foundation

/// What the app and its updater share: where new versions are published, and how they talk.
enum UpdateSource {
    static let service = "local.FootballScores.Updater"
    static let feed = URL(string: "https://api.github.com/repos/nicknln/footie/releases/latest")!
    static let downloads = "https://github.com/nicknln/footie/releases/download/"

    static func latest() async throws -> PublishedVersion {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let latest = PublishedVersion(data) else { throw URLError(.badServerResponse) }
        return latest
    }
}

/// The newest version on GitHub.
struct PublishedVersion: Equatable, Sendable {
    struct Package: Equatable, Sendable {
        let url: URL
        /// The checksum GitHub worked out when the file was uploaded.
        let sha256: String
    }
    let version: String
    let package: Package?

    init?(_ data: Data) {
        struct Reply: Decodable {
            struct Asset: Decodable { let name: String, digest: String?, browser_download_url: URL }
            let tag_name: String
            let assets: [Asset]?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        version = String(reply.tag_name.trimmingPrefix("v"))
        guard version.first?.isNumber == true else { return nil }
        package = (reply.assets ?? []).lazy.compactMap { asset in
            guard asset.name.hasSuffix(".pkg"), asset.browser_download_url.absoluteString.hasPrefix(UpdateSource.downloads),
                  let digest = asset.digest, digest.hasPrefix("sha256:") else { return nil }
            return Package(url: asset.browser_download_url, sha256: String(digest.dropFirst(7)))
        }.first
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
