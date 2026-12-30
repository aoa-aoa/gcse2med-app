import Foundation
import Observation
import UIKit
import UserNotifications

/// Notifications: the practice reminder (scheduled on the phone), and
/// pushes for lessons, tutor messages and marks (sent by the
/// dispatch-notifications Edge Function to the token saved in push_tokens).
@MainActor
enum Push {
    private static let tokenKey = "g2m-apns-token"
    private static let reminderID = "g2m-daily-reminder"

    /// This phone's APNs token, once iOS has given us one.
    static var deviceToken: String? { UserDefaults.standard.string(forKey: tokenKey) }

    enum Result { case ok, denied, unsupported }

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asks for permission (if needed) and registers this phone for pushes.
    @discardableResult
    static func register(ask: Bool = true) async -> Result {
        let center = UNUserNotificationCenter.current()
        var status = await status()
        if status == .notDetermined && ask {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            status = granted ? .authorized : .denied
        }
        guard status == .authorized || status == .provisional else { return .denied }
        UIApplication.shared.registerForRemoteNotifications()
        return .ok
    }

    static func didRegister(token data: Data) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: tokenKey)
        Task { await saveToken() }
    }

    /// Links this phone's token to the signed-in account.
    static func saveToken() async {
        guard let token = deviceToken, let uid = API.shared.userID else { return }
        try? await API.shared.from("push_tokens").upsert([[
            "token": .string(token), "user_id": .string(uid), "platform": "ios", "last_seen": .string(Dates.iso()),
        ]])
    }

    /// The practice nudge the student asked for: every day, or one day a week.
    static func scheduleReminder(for profile: Profile?) async {
        await scheduleReminder(at: profile?.reminderTime, weekday: profile?.weeklyReminder == true ? profile?.reminderWeekday : nil)
    }

    /// A nudge at a time ("17:30"), every day or on one weekday (1 is Sunday). Nil turns it off.
    static func scheduleReminder(at time: String?, weekday: Int? = nil) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        guard let time, await status() == .authorized else { return }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return }
        let content = UNMutableNotificationContent()
        content.title = weekday == nil ? "Time for a quick round" : "Time for this week's revision"
        content.body = weekday == nil ? "Today's plan is ready." : "Your plan is ready when you are."
        content.sound = .default
        var when = DateComponents()
        when.hour = parts[0]
        when.minute = parts[1]
        if let weekday { when.weekday = weekday }
        when.timeZone = Dates.london
        let request = UNNotificationRequest(identifier: reminderID, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true))
        try? await center.add(request)
    }
}

/// The last notification someone tapped, for the app to open the right screen.
@MainActor
@Observable
final class NotificationTaps {
    static let shared = NotificationTaps()
    var pending: [String: JSONValue]?
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in Push.didRegister(token: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Simulators and builds without the Push Notifications capability land here. Reminders still work.
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        // Expo-style pushes keep their data under "body"; plain APNs pushes at the top level.
        let raw = (info["body"] as? [String: Any]) ?? info.filter { ($0.key as? String) != "aps" }.reduce(into: [String: Any]()) { out, pair in
            if let k = pair.key as? String { out[k] = pair.value }
        }
        var data: [String: JSONValue] = [:]
        for (k, v) in raw {
            if let s = v as? String { data[k] = .string(s) } else if let n = v as? NSNumber { data[k] = .number(n.doubleValue) }
        }
        await MainActor.run { NotificationTaps.shared.pending = data }
    }
}
