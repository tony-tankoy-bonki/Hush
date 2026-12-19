import Foundation
import BackgroundTasks
import UserNotifications
import UIKit
import WebKit

/// Checks Instagram's web inbox for new DMs and posts local notifications.
/// Instagram has no push for third-party apps, so this runs when iOS gives us
/// background time (usually every 15 minutes to a few hours) and when the app opens.
final class MessageAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = MessageAlerts()
    static let refreshTaskID = "com.tankoybonki.hush.refresh"
    private static let alertedKey = "alertedItems"
    private static let inboxURL = URL(string: "https://www.instagram.com/api/v1/direct_v2/inbox/?persistentBadging=true&folder=&limit=20")!
    /// Instagram web's public app ID, sent by the website itself. GUESS: may change.
    static let webAppID = "936619743392459"

    /// Set by the web view so a tapped alert opens the chat.
    var openURL: ((URL) -> Void)?
    private var pendingURL: URL?

    /// Shows the iOS permission prompt (only the first time; later calls return the saved answer).
    @discardableResult
    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func permissionStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// The message alerts switch can't stay on while iOS has notifications off
    /// for Hush (it would look on but never alert).
    static func shouldSwitchOff(enabled: Bool, status: UNAuthorizationStatus) -> Bool {
        enabled && status == .denied
    }

    /// True once the user has logged in to Instagram in the web view.
    func isLoggedIn() async -> Bool {
        await cookies().contains { $0.name == "sessionid" && Self.appliesToInbox($0) }
    }

    /// Background inbox checks need both the user's consent in Hush (the
    /// message alerts switch) and iOS notification permission.
    func isAllowed(enabled: Bool) async -> Bool {
        guard enabled else { return false }
        return await permissionStatus() == .authorized
    }

    /// Asks iOS for background time only when checks are allowed; otherwise
    /// drops any check already scheduled.
    func scheduleRefreshIfAllowed(enabled: Bool) async {
        if await isAllowed(enabled: enabled) {
            scheduleRefresh()
        } else {
            cancelRefresh()
        }
    }

    private func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    /// Called when message alerts are turned off.
    func cancelRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
    }

    /// After logout: forget which messages were alerted, and clear the badge
    /// and any alerts still showing, so nothing from the old account lingers.
    func resetAfterLogout() {
        UserDefaults.standard.removeObject(forKey: Self.alertedKey)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        clearBadge()
    }

    /// One check: fetch inbox, alert for new messages, update the icon badge.
    func check(enabled: Bool) async {
        guard await isAllowed(enabled: enabled), let inbox = await fetchInbox() else { return }
        let alerted = UserDefaults.standard.dictionary(forKey: Self.alertedKey) as? [String: String] ?? [:]
        let plan = AlertPlanner.step(inbox: inbox, alerted: alerted)
        for alert in plan.post { await post(alert) }
        UserDefaults.standard.set(plan.alerted, forKey: Self.alertedKey)
        await setBadge(inbox.unreadCount)
    }

    func clearBadge() { Task { await setBadge(0) } }

    @MainActor private func setBadge(_ n: Int) async {
        if #available(iOS 17.0, *) {
            try? await UNUserNotificationCenter.current().setBadgeCount(n)
        } else {
            UIApplication.shared.applicationIconBadgeNumber = n
        }
    }

    private func post(_ alert: AlertPlanner.Alert) async {
        let c = UNMutableNotificationContent()
        c.title = alert.title
        c.body = alert.body
        c.sound = .default
        c.threadIdentifier = alert.threadID
        c.userInfo = ["url": "https://www.instagram.com/direct/t/\(alert.threadID)/"]
        let req = UNNotificationRequest(identifier: "\(alert.threadID)-\(alert.itemID)", content: c, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }

    @MainActor private func cookies() async -> [HTTPCookie] {
        await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cont.resume(returning: $0) }
        }
    }

    // WebKit returns cookies from every site in the data store. Send only
    // cookies scoped to the inbox host and a matching path.
    static func appliesToInbox(_ cookie: HTTPCookie) -> Bool {
        appliesToInstagram(cookie, path: inboxURL.path)
    }

    /// A live cookie for www.instagram.com whose path covers `requestPath`
    /// (also used by AccountSearchClient).
    static func appliesToInstagram(_ cookie: HTTPCookie, path requestPath: String) -> Bool {
        let domain = cookie.domain.lowercased()
        guard ["instagram.com", ".instagram.com", "www.instagram.com", ".www.instagram.com"].contains(domain),
              cookie.expiresDate.map({ $0 > Date() }) ?? true else { return false }
        let path = cookie.path
        return path.hasPrefix("/") && (requestPath == path ||
            requestPath.hasPrefix(path.hasSuffix("/") ? path : path + "/"))
    }

    private func fetchInbox() async -> Inbox? {
        let all = await cookies().filter { Self.appliesToInbox($0) }
        guard all.contains(where: { $0.name == "sessionid" }) else { return nil } // not logged in
        var req = URLRequest(url: Self.inboxURL)
        req.timeoutInterval = 20
        req.setValue(InstagramWebView.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(Self.webAppID, forHTTPHeaderField: "X-IG-App-ID")
        req.setValue("https://www.instagram.com/direct/inbox/", forHTTPHeaderField: "Referer")
        if let csrf = all.first(where: { $0.name == "csrftoken" })?.value {
            req.setValue(csrf, forHTTPHeaderField: "X-CSRFToken")
        }
        for (name, value) in HTTPCookie.requestHeaderFields(with: all) {
            req.setValue(value, forHTTPHeaderField: name)
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let result = try? await session.data(for: req, delegate: NoRedirectPolicy()),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return InboxParser.parse(result.0)
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) else { return }
        await MainActor.run {
            if let open = self.openURL { open(url) } else { self.pendingURL = url }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }

    /// Called once the web view exists, for an alert tapped before launch finished.
    func takePendingURL() -> URL? {
        defer { pendingURL = nil }
        return pendingURL
    }
}


// A redirect (including a login challenge) is not an inbox or search response.
// Never forward manually attached authentication headers to a new URL.
final class NoRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
