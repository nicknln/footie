import AppKit
import Observation
import UserNotifications

/// Shows match alerts through macOS notifications.
@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Problem {
        case turnedOff, unavailable

        var message: String {
            switch self {
            case .turnedOff: "Notifications are off in System Settings."
            case .unavailable: "macOS can't send notifications for this copy of the app. Move it to Applications and reopen it."
            }
        }
    }

    private(set) var problem: Problem?
    private(set) var isAllowed = false
    /// False after "Not Now" in the welcome, until something else asks for permission.
    @ObservationIgnored var asksAtLaunch: Bool {
        get { !UserDefaults.standard.bool(forKey: "skipsPermission") }
        set { UserDefaults.standard.set(!newValue, forKey: "skipsPermission") }
    }
    private var requestFailed = false
    /// Called with the match ID when a notification is clicked.
    @ObservationIgnored var onOpen: ((String) -> Void)?
    /// Called with the match ID when "Mute this match" is clicked.
    @ObservationIgnored var onMute: ((String) -> Void)?
    /// The alert being prepared, so the next one can't overtake it.
    @ObservationIgnored private var sending: Task<Void, Never>?
    private nonisolated static let category = "match", muteAction = "mute"

    func activate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let mute = UNNotificationAction(identifier: Self.muteAction, title: "Mute this match", options: [], icon: UNNotificationActionIcon(systemImageName: "bell.slash"))
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [mute], intentIdentifiers: [])])
    }

    /// macOS asks the user only the first time this is called.
    func requestPermission() {
        asksAtLaunch = true
        Task {
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                requestFailed = false
            } catch {
                requestFailed = true
            }
            await refreshPermission()
        }
    }

    func refreshPermission() async {
        let status = await Self.currentStatus()
        isAllowed = status == .authorized || status == .provisional
        switch status {
        case .authorized, .provisional: problem = nil
        case .denied: problem = .turnedOff
        default: problem = requestFailed ? .unavailable : nil
        }
    }

    private nonisolated static func currentStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func send(_ alert: MatchAlert, crestOf team: Team, isSample: Bool) {
        sending = Task { [previous = sending] in
            await previous?.value
            let content = Self.content(for: alert, crest: await Self.crest(of: team), isSample: isSample)
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// The crest as a file macOS can attach, or nil if it takes too long. A goal alert shouldn't wait for a picture.
    private static func crest(of team: Team) async -> URL? {
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        let firstToFinish = AsyncStream<URL?> { stream in
            Task { stream.yield(await Crest.file(of: team, isDark: isDark)); stream.finish() }
            Task { try? await Task.sleep(for: .seconds(3)); stream.yield(nil); stream.finish() }
        }
        for await file in firstToFinish { return file }
        return nil
    }

    static func content(for alert: MatchAlert, crest: URL?, isSample: Bool) -> sending UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        if isSample { content.subtitle = "Sample data" }
        content.sound = .default
        content.threadIdentifier = alert.match.id
        content.userInfo = ["matchID": alert.match.id]
        // There is nothing left to mute at full time.
        if alert.kind != .fullTime { content.categoryIdentifier = category }
        if let crest, let picture = try? UNNotificationAttachment(identifier: "crest", url: crest) { content.attachments = [picture] }
        return content
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        if let id = info["matchID"] as? String {
            switch response.actionIdentifier {
            case UNNotificationDefaultActionIdentifier: Task { @MainActor in onOpen?(id) }
            case Self.muteAction: Task { @MainActor in onMute?(id) }
            default: break
            }
        }
        completionHandler()
    }
}
