import Foundation
import Observation

/// Looks for a newer version on GitHub, at launch and when asked. It opens the download page rather than installing
/// anything, because a sandboxed app can't replace itself.
@MainActor
@Observable
final class UpdateChecker {
    enum Result: Equatable {
        case upToDate, available(String), failed

        var title: String {
            switch self {
            case .upToDate: "You're up to date"
            case .available(let version): "Football Scores \(version) is available"
            case .failed: "Couldn't check for updates"
            }
        }

        var message: String {
            switch self {
            case .upToDate: "Football Scores \(Release.current) is the latest version."
            case .available: "You have \(Release.current). Download the new version, then open it to install."
            case .failed: "The download page couldn't be reached. Check your connection, or try again later."
            }
        }
    }

    nonisolated static let downloads = URL(string: "https://github.com/nicknln/footie/releases/latest")!
    private nonisolated static let feed = URL(string: "https://api.github.com/repos/nicknln/footie/releases/latest")!

    private(set) var isChecking = false
    /// The answer to show, until it's dismissed.
    var result: Result?
    @ObservationIgnored private let load: @Sendable () async throws -> Data

    init(load: @escaping @Sendable () async throws -> Data = UpdateChecker.latest) { self.load = load }

    func check(current: String = Release.current) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        guard let data = try? await load(), let version = Self.version(in: data) else { return result = .failed }
        result = Release.isNewer(version, than: current) ? .available(version) : .upToDate
    }

    /// The check at launch, which says nothing unless there's a newer version.
    func checkQuietly(current: String = Release.current) async {
        guard let data = try? await load(), let version = Self.version(in: data), Release.isNewer(version, than: current) else { return }
        // The user may have asked in the meantime, and gets that answer instead.
        if result == nil, !isChecking { result = .available(version) }
    }

    /// The newest version, from a tag such as "v1.2".
    nonisolated static func version(in data: Data) -> String? {
        struct Latest: Decodable { let tag_name: String }
        guard let tag = try? JSONDecoder().decode(Latest.self, from: data).tag_name else { return nil }
        let version = tag.trimmingPrefix("v")
        return version.first?.isNumber == true ? String(version) : nil
    }

    private nonisolated static func latest() async throws -> Data {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
