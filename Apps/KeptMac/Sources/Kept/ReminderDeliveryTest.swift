#if DEBUG && KEPT_NOTIFICATION_TESTS
import Foundation
import UserNotifications

/// Only run against the temporary UI fixture. Exercise the real system clock and notification center.
@MainActor final class ReminderDeliveryTest: NSObject, UNUserNotificationCenterDelegate {
    private var received = false

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.identifier.hasPrefix("kept.review."),
           notification.request.content.body == "Your cards are ready for review." {
            await MainActor.run { received = true }
        }
        return []
    }

    func run(in library: Library) async throws {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        defer {
            library.stopReminders()
            center.delegate = nil
        }
        try await Reminders.authorize()
        var settings = library.settings
        settings.reminder = true
        let now = Date.now
        let next = Calendar.current.dateComponents([.hour, .minute], from: now + 70)
        settings.minuteOfDay = next.hour! * 60 + next.minute!
        try await library.update(settings)
        try await library.maintain(at: now)
        for _ in 0..<85 where !received { try await Task.sleep(for: .seconds(1)) }
        guard received else { throw CocoaError(.coderValueNotFound) }
        let remaining = await center.pendingNotificationRequests()
        guard remaining.contains(where: { $0.identifier.hasPrefix("kept.review.") }) else {
            throw CocoaError(.coderValueNotFound)
        }
        settings.reminder = false
        try await library.update(settings)
        let after = await center.pendingNotificationRequests()
        guard !after.contains(where: { $0.identifier.hasPrefix("kept.review.") }) else {
            throw CocoaError(.coderInvalidValue)
        }
    }
}
#endif
