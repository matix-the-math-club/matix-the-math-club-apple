import Foundation
import UserNotifications
#if os(iOS)
import BackgroundTasks
import UIKit
#else
import AppKit
#endif

/// Math Chat notifications: the Swift version of Android's MatixNotify.kt.
///
/// When someone sends a Math Chat message, the app also writes a small "ping"
/// to /chatPing/<receiver>/<sender> = {at, name}. Messages are end-to-end
/// encrypted, so a notification only says who wrote, never what they wrote.
///  - App open: the web code watches the pings and asks us to show a notification.
///  - App closed (iPhone/iPad): a background refresh checks the pings now and then.
/// On January 1 the same refresh also checks if an owner is on during the New Year event (1.2.9, MAT-70).
enum MatixNotify {
    static let openChatKey = "matix_open_chat"
    static let refreshTask = "com.matixthemathclub.matix.pings"
    private static let db = "https://matix-1d538-default-rtdb.firebaseio.com"
    private static let store = UserDefaults.standard
    private static let kUser = "notify_user", kSeen = "notify_seen_at", kForeground = "notify_foreground", kOwnerTold = "notify_owner_told"

    static func allowed() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return s == .authorized || s == .provisional
    }

    /// Shows the system "Allow notifications?" prompt. Returns false when it was already refused.
    static func ask() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .denied { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @MainActor static func openSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
        #endif
    }

    static func setUser(_ user: String?) {
        if let user, !user.isEmpty {
            if store.string(forKey: kUser) != user {
                store.set(user, forKey: kUser)
                store.set(Date().timeIntervalSince1970 * 1000, forKey: kSeen)
            }
            schedule()
        } else {
            store.removeObject(forKey: kUser)
        }
    }

    static func markSeen(_ at: Double) {
        if at > store.double(forKey: kSeen) { store.set(at, forKey: kSeen) }
    }

    static func setForeground(_ on: Bool) { store.set(on, forKey: kForeground) }

    static func showChat(from: String, name: String, title: String? = nil, body: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title ?? "🧮 \(name)"
        content.body = body ?? "sent you a message in Math Chat"
        content.sound = .default
        content.threadIdentifier = "math_chat"
        content.userInfo = [openChatKey: from]
        // Same id per sender: a new message replaces the old banner instead of stacking.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "chat:\(from)", content: content, trigger: nil))
    }

    /// January 1 only: one tiny read, and at most one notification every 3 hours.
    static func checkOwner() async {
        let day = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: Date())
        guard day.month == 1, day.day == 1, let user = store.string(forKey: kUser), !store.bool(forKey: kForeground) else { return }
        let now = Date().timeIntervalSince1970 * 1000
        guard now - store.double(forKey: kOwnerTold) > 3 * 3_600_000, await allowed(),
              let url = URL(string: "\(db)/events/nyowner.json") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let owner = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              owner["by"] as? String != user,
              let at = (owner["at"] as? NSNumber)?.doubleValue, now - at < 10 * 60_000 else { return }
        store.set(now, forKey: kOwnerTold)
        // "matix-event": the page opens the live event for this sender
        showChat(from: "matix-event", name: "Matix", title: "👑 THE OWNER IS ON",
                 body: "Play the live event to get special stuff like bonus points and other stuff!")
    }

    /// Reads the pings once and notifies about anything newer than what was already seen.
    @discardableResult
    static func checkPings() async -> Bool {
        guard let user = store.string(forKey: kUser) else { return true }
        if store.bool(forKey: kForeground) { return true } // the open app shows them itself
        guard let who = user.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(db)/chatPing/\(who).json") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        guard let pings = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return true }
        let seen = store.double(forKey: kSeen)
        var newest = seen
        for (from, value) in pings {
            guard let entry = value as? [String: Any], let at = (entry["at"] as? NSNumber)?.doubleValue, at > seen else { continue }
            let name = (entry["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? from
            showChat(from: from, name: name)
            newest = max(newest, at)
        }
        if newest > seen { store.set(newest, forKey: kSeen) }
        return true
    }

    // MARK: Background refresh (iPhone / iPad)

    static func registerBackground() {
        #if os(iOS)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTask, using: nil) { task in
            schedule()
            let work = Task {
                await checkOwner()
                task.setTaskCompleted(success: await checkPings())
            }
            task.expirationHandler = { work.cancel() }
        }
        #endif
    }

    static func schedule() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }
}
