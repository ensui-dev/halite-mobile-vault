import Foundation
import UserNotifications
import VaultModel

/// The backup reminder as a local notification (vault.md §9, DM9). It's scheduled ahead, for
/// the model's plan, and replaced whenever the plan changes; a backup clears it.
enum ReminderNotifications {
    static let id = "backup-reminder"
    private static var center: UNUserNotificationCenter { .current() }

    /// Replaces the pending reminder with `plan` (none: just removes it). A plan already due
    /// waits an hour: the person is in the app now, where the banner says the same.
    static func schedule(_ plan: ReminderPlan?) async {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let plan else { return }
        let content = UNMutableNotificationContent()
        content.title = ReminderPlan.title
        content.body = plan.body
        let when = max(plan.date, Date().addingTimeInterval(3600))
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: when)
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        try? await center.add(request)
    }

    /// A reminder that was shown: the model counts the month from it.
    @MainActor
    static func collectShown(into model: AppModel) async {
        let shown = await center.deliveredNotifications().filter { $0.request.identifier == id }
        for n in shown { model.reminderShown(at: n.date) }
        if !shown.isEmpty { center.removeDeliveredNotifications(withIdentifiers: [id]) }
    }

    static func status() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// The system's prompt. True if notifications are allowed.
    static func request() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }
}
