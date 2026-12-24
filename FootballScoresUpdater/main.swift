import AppKit
import CryptoKit
import Security
import XPC

// Replaces the app with the latest version. The app itself is sandboxed and can't, so this small helper
// runs outside the sandbox, and only while an update is being installed.

struct Problem: Error {
    let words: String
    init(_ words: String) { self.words = words }
}

/// The app this helper is inside: Contents/XPCServices/FootballScoresUpdater.xpc.
let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func info(of app: URL) -> [String: Any] {
    (try? Data(contentsOf: app.appending(path: "Contents/Info.plist")))
        .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
}

/// Downloads the latest version into a folder, checks it, and returns the app.
func prepare(in work: URL) async throws -> URL {
    guard let latest = try? await UpdateSource.latest() else { throw Problem("GitHub couldn't be reached. Check your connection, then try again.") }
    guard let current = info(of: app)["CFBundleShortVersionString"] as? String, PublishedVersion.isNewer(latest.version, than: current) else {
        throw Problem("You already have the latest version.")
    }
    guard let package = latest.package else { throw Problem("Version \(latest.version) isn't ready to download yet. Try again later.") }

    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

    let file = work.appending(path: "update.pkg")
    do {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        let (download, response) = try await URLSession(configuration: config).download(from: package.url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try FileManager.default.moveItem(at: download, to: file)
    } catch {
        throw Problem("The download didn't finish. Check your connection, then try again.")
    }
    let hash = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
    guard hash == package.sha256 else { throw Problem("The download was damaged, so it wasn't installed. Try again.") }

    let expanded = work.appending(path: "expanded")
    try run("/usr/sbin/pkgutil", "--expand-full", file.path, expanded.path)
    let new = expanded.appending(path: "Payload/Football Scores.app")
    let details = info(of: new)
    guard details["CFBundleIdentifier"] as? String == "local.FootballScores",
          details["CFBundleShortVersionString"] as? String == latest.version, isIntact(new) else {
        throw Problem("The download isn't a working copy of Football Scores, so it wasn't installed.")
    }
    return new
}

/// Puts the new app beside the old one, then swaps them in one step, so there's always a whole app there.
func replace(_ old: URL, with new: URL) throws {
    let beside = old.deletingLastPathComponent().appending(path: ".Football Scores \(UUID().uuidString).app")
    do {
        try FileManager.default.copyItem(at: new, to: beside)
        guard renamex_np(beside.path, old.path, UInt32(RENAME_SWAP)) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EPERM) }
    } catch {
        try? FileManager.default.removeItem(at: beside)
        throw Problem("macOS didn't allow the app to be replaced. Check that Football Scores is in your Applications folder and that you're an administrator of this Mac.")
    }
    // Now the old version.
    try? FileManager.default.removeItem(at: beside)
}

func isIntact(_ app: URL) -> Bool {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
    let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
}

func run(_ tool: String, _ arguments: String...) throws {
    let process = Process()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Problem("The download couldn't be opened. Try again.") }
}

/// Opens the new version. The old one quits when it hears that this worked.
@MainActor func open(_ app: URL) async throws {
    let options = NSWorkspace.OpenConfiguration()
    options.createsNewApplicationInstance = true
    do { _ = try await NSWorkspace.shared.openApplication(at: app, configuration: options) } catch {
        throw Problem("The new version is installed. Quit Football Scores and open it again to use it.")
    }
}

/// A message waiting for its answer, which XPC lets any thread send.
struct Waiting: @unchecked Sendable {
    let message: XPCReceivedMessage
    func answer(_ reply: InstallReply) { message.reply(reply) }
}

/// The update under way. It's dropped if the app cancels or goes away.
actor Work {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var preparing: Task<URL, any Error>?

    func answer(_ request: InstallRequest) async -> InstallReply {
        do {
            switch request {
            case .prepare:
                guard preparing == nil else { throw Problem("An update is already being installed.") }
                let task = Task { [folder] in try await prepare(in: folder) }
                preparing = task
                _ = try await task.value
            case .finish:
                guard let new = try await preparing?.value else { throw Problem("Something went wrong. Try again later.") }
                try replace(app, with: new)
                stop()
                try await open(app)
            }
            return InstallReply()
        } catch {
            stop()
            return InstallReply(problem: (error as? Problem)?.words ?? "Something went wrong. Try again later.")
        }
    }

    func stop() {
        preparing?.cancel()
        preparing = nil
        try? FileManager.default.removeItem(at: folder)
    }
}

let listener = try XPCListener(service: UpdateSource.service) { request in
    let work = Work()
    return request.accept { (message: XPCReceivedMessage) -> (any Encodable)? in
        guard let request = try? message.decode(as: InstallRequest.self) else { return InstallReply(problem: "Something went wrong. Try again later.") }
        let waiting = Waiting(message: message)
        return message.handoffReply(to: .global()) { Task { waiting.answer(await work.answer(request)) } }
    } cancellationHandler: { _ in Task { await work.stop() } }
}
dispatchMain()
