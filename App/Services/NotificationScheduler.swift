import Foundation
import UserNotifications
import TimerCore

/// Fallback alerts via local notifications (AlarmKit not authorised, sound OFF,
/// or the stopwatch's 99:59:59 limit).
@MainActor
final class NotificationScheduler {
    static let identifierPrefix = "visualtimer.alert."

    private let center = UNUserNotificationCenter.current()

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces all of our pending notifications with the plan's alerts.
    func apply(_ plan: AlertPlan) async {
        await cancelAll()
        let now = Date()
        for (index, alert) in plan.alerts.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.threadIdentifier = "visual-timer"
            content.interruptionLevel = .timeSensitive
            if plan.playsSound {
                content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: SoundLibrary.shared.selectedFileName))
            }
            // Relative trigger computed from the absolute deadline right before adding.
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, alert.fireDate.timeIntervalSince(now)),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: Self.identifierPrefix + String(index),
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
    }

    func cancelAll() async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Foreground presentation: show the banner but no sound — the app plays the beep itself.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
