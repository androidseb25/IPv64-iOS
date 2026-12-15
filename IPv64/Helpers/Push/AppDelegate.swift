import UIKit
import UserNotifications
import SwiftyBeaver

/// APNs registration (spec 01 §9): the token goes to SecNtfy via `PushRegistrar` on every launch.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set by `IPv64App` once the scene is up; a token that arrived earlier is handed over then.
    var registrar: PushRegistrar? {
        didSet { deliverPendingToken() }
    }
    private var pendingToken: String?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = iLogger.shared   // log file destination (System Logs)
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()   // no prompt; the permission is asked in Push setup step 1
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        pendingToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        deliverPendingToken()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        iLogger.log.warning("APNs registration failed: \(error.localizedDescription)")
    }

    private func deliverPendingToken() {
        guard let registrar, let token = pendingToken else { return }
        pendingToken = nil
        Task { await registrar.apnsTokenReceived(token) }
    }

    /// Show pushes while the app is open (the Notification Service Extension already decrypted them).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Tapping a push removes only that one from Notification Center; the badge follows the rest.
    /// Completion-handler form on purpose: the async form completes off the main thread and UIKit aborts (assertion).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        center.removeDeliveredNotifications(withIdentifiers: [id])   // so the parallel sync on activation doesn't count it either
        completionHandler()
        Task { await Self.syncBadge(excluding: id) }
    }

    /// Badge and the extension's counter (App Group key `BADGE_COUNT`) = notifications still in Notification Center.
    /// `excluding`: a tapped notification iOS may not have removed yet.
    nonisolated static func syncBadge(excluding identifier: String? = nil) async {
        let center = UNUserNotificationCenter.current()
        let count = await center.deliveredNotifications().count { $0.request.identifier != identifier }
        UserStorage.sharedDefault?.set(count, forKey: "BADGE_COUNT")
        try? await center.setBadgeCount(count)
    }
}
