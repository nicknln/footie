import AppKit
import Observation
import XPC

/// Looks for a newer version at launch and when asked, and has the updater install it.
@MainActor
@Observable
final class UpdateChecker {
    enum Result: Equatable {
        case upToDate, available(String), checkFailed, installFailed(String)

        var title: String {
            switch self {
            case .upToDate: "You're up to date"
            case .available(let version): "Football Scores \(version) is available"
            case .checkFailed: "Couldn't check for updates"
            case .installFailed: "Couldn't update Football Scores"
            }
        }

        var message: String {
            switch self {
            case .upToDate: "Football Scores \(Release.current) is the latest version."
            case .available: "You have \(Release.current). Updating takes a few seconds, then the app reopens by itself."
            case .checkFailed: "GitHub couldn't be reached. Check your connection, or try again later."
            case .installFailed(let problem): problem
            }
        }
    }

    private(set) var isChecking = false
    /// The version being installed.
    private(set) var installing: String?
    /// True for the last moment, when it's too late to cancel.
    private(set) var isFinishing = false
    /// The answer to show, until it's dismissed.
    var result: Result?
    @ObservationIgnored private let latest: @Sendable () async throws -> PublishedVersion
    @ObservationIgnored private var session: XPCSession?

    init(latest: @escaping @Sendable () async throws -> PublishedVersion = UpdateSource.latest) { self.latest = latest }

    func check(current: String = Release.current) async {
        guard !isChecking, installing == nil else { return }
        isChecking = true
        defer { isChecking = false }
        guard let version = try? await latest().version else { return result = .checkFailed }
        result = PublishedVersion.isNewer(version, than: current) ? .available(version) : .upToDate
    }

    /// The check at launch, which says nothing unless there's a newer version.
    func checkQuietly(current: String = Release.current) async {
        guard let version = try? await latest().version, PublishedVersion.isNewer(version, than: current) else { return }
        // The user may have asked in the meantime, and gets that answer instead.
        if result == nil, !isChecking, installing == nil { result = .available(version) }
    }

    /// Downloads and installs the latest version, which then opens in place of this one.
    func install(_ version: String) async {
        guard installing == nil else { return }
        installing = version
        isFinishing = false
        do {
            let session = try XPCSession(xpcService: UpdateSource.service)
            self.session = session
            defer {
                session.cancel(reason: "Finished")
                if self.session === session { self.session = nil }
            }
            let prepared = try await Self.send(.prepare, to: session)
            // Cancelled, and perhaps started again since.
            guard self.session === session else { return }
            if let problem = prepared.problem { return fail(problem) }
            isFinishing = true
            if let problem = try await Self.send(.finish, to: session).problem { return fail(problem) }
        } catch {
            if installing != nil { fail("The updater stopped unexpectedly. Try again.") }
            return
        }
        // The new version is open. Without this, macOS keeps the app running while the progress shows.
        for window in NSApp.windows { window.preventsApplicationTerminationWhenModal = false }
        NSApp.terminate(nil)
    }

    func cancelInstall() {
        guard !isFinishing else { return }
        installing = nil
        let old = session
        session = nil
        old?.cancel(reason: "Cancelled")
    }

    private func fail(_ problem: String) {
        installing = nil
        result = .installFailed(problem)
    }

    private nonisolated static func send(_ request: InstallRequest, to session: XPCSession) async throws -> InstallReply {
        try await withCheckedThrowingContinuation { continuation in
            do {
                try session.send(request) { (answer: Swift.Result<InstallReply, any Error>) in continuation.resume(with: answer) }
            } catch { continuation.resume(throwing: error) }
        }
    }
}
